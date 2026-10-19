/* SPDX-License-Identifier: GPL-2.0 */
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>

#include <gst/app/gstappsink.h>
#include <gst/video/video.h>
#include <pipewire/pipewire.h>
#include <spa/param/video/format-utils.h>

#define WIDTH 1920
#define HEIGHT 1080
#define FPS 30
#define STRIDE (WIDTH * 2)
#define FRAME_SIZE (STRIDE * HEIGHT)

struct camera {
	struct pw_main_loop *loop;
	struct pw_stream *stream;
	struct spa_source *timer;
	struct spa_source *idle_timer;
	GstElement *pipeline;
	GstAppSink *sink;
	GstSample *sample;
	const char *source;
	uint32_t sequence;
	int result;
	bool shutting_down;
	gint64 last_frame_time;
};

static void fail(struct camera *camera, const char *message)
{
	fprintf(stderr, "Camera provider error: %s\n", message);
	camera->result = 1;
	pw_main_loop_quit(camera->loop);
}

static void stop_capture(struct camera *camera)
{
	pw_loop_update_timer(pw_main_loop_get_loop(camera->loop),
			     camera->timer, NULL, NULL, false);
	if (camera->pipeline) {
		fprintf(stderr, "No active consumers: releasing camera capture\n");
		if (gst_element_set_state(camera->pipeline, GST_STATE_NULL) ==
		    GST_STATE_CHANGE_FAILURE)
			fail(camera, "camera failed to enter NULL state");
		if (camera->sink)
			gst_object_unref(camera->sink);
		gst_object_unref(camera->pipeline);
		camera->sink = NULL;
		camera->pipeline = NULL;
	}
	gst_clear_sample(&camera->sample);
}

static void on_idle(void *userdata, uint64_t expirations)
{
	(void)expirations;
	stop_capture(userdata);
}

static void start_capture(struct camera *camera)
{
	GError *error = NULL;
	char *description;
	struct timespec first = { .tv_nsec = 1 };
	struct timespec interval = { .tv_nsec = SPA_NSEC_PER_SEC / FPS };

	pw_loop_update_timer(pw_main_loop_get_loop(camera->loop),
			     camera->idle_timer, NULL, NULL, false);
	if (camera->pipeline)
		goto activate;
	description = g_strdup_printf(
		"%s ! video/x-raw,format=NV12,width=%d,height=%d,framerate=%d/1 "
		"! videoconvert ! video/x-raw,format=YUY2 "
		"! appsink name=frames max-buffers=1 drop=true sync=false "
		"enable-last-sample=false",
		camera->source, WIDTH, HEIGHT, FPS);
	camera->pipeline = gst_parse_launch(description, &error);
	g_free(description);
	if (error) {
		fail(camera, error->message);
		g_error_free(error);
		return;
	}
	if (!camera->pipeline) {
		fail(camera, "unable to construct capture pipeline");
		return;
	}
	camera->sink = GST_APP_SINK(gst_bin_get_by_name(
		GST_BIN(camera->pipeline), "frames"));
	if (!camera->sink) {
		fail(camera, "capture pipeline has no appsink");
		return;
	}
	fprintf(stderr, "Consumer active: starting camera capture\n");
	if (gst_element_set_state(camera->pipeline, GST_STATE_PLAYING) ==
	    GST_STATE_CHANGE_FAILURE) {
		fail(camera, "camera failed to start");
		return;
	}
activate:
	camera->last_frame_time = g_get_monotonic_time();
	pw_loop_update_timer(pw_main_loop_get_loop(camera->loop),
			     camera->timer, &first, &interval, false);
}

static void on_state(void *userdata, enum pw_stream_state old,
		     enum pw_stream_state state, const char *error)
{
	struct camera *camera = userdata;
	(void)old;
	fprintf(stderr, "PipeWire camera state: %s\n", pw_stream_state_as_string(state));
	switch (state) {
	case PW_STREAM_STATE_STREAMING:
		start_capture(camera);
		break;
	case PW_STREAM_STATE_PAUSED:
	{
		/* Relinking a second client can briefly pause an otherwise active source. */
		struct timespec grace = { .tv_sec = 1 };
		pw_loop_update_timer(pw_main_loop_get_loop(camera->loop),
				     camera->timer, NULL, NULL, false);
		if (camera->pipeline)
			pw_loop_update_timer(pw_main_loop_get_loop(camera->loop),
					     camera->idle_timer, &grace, NULL, false);
		break;
	}
	case PW_STREAM_STATE_ERROR:
		fail(camera, error ? error : "PipeWire stream failed");
		break;
	case PW_STREAM_STATE_UNCONNECTED:
		if (!camera->shutting_down)
			fail(camera, "PipeWire disconnected");
		break;
	default:
		break;
	}
}

static void on_format(void *userdata, uint32_t id, const struct spa_pod *param)
{
	struct camera *camera = userdata;
	struct spa_video_info_raw format = { 0 };
	uint8_t storage[512];
	struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(storage, sizeof(storage));
	const struct spa_pod *params[2];

	if (id != SPA_PARAM_Format || !param)
		return;
	if (spa_format_video_raw_parse(param, &format) < 0 ||
	    format.format != SPA_VIDEO_FORMAT_YUY2 ||
	    format.size.width != WIDTH || format.size.height != HEIGHT) {
		fail(camera, "consumer negotiated an unsupported format");
		return;
	}
	params[0] = spa_pod_builder_add_object(&builder,
		SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
		SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(4, 2, 16),
		SPA_PARAM_BUFFERS_blocks, SPA_POD_Int(1),
		SPA_PARAM_BUFFERS_size, SPA_POD_Int(FRAME_SIZE),
		SPA_PARAM_BUFFERS_stride, SPA_POD_Int(STRIDE));
	params[1] = spa_pod_builder_add_object(&builder,
		SPA_TYPE_OBJECT_ParamMeta, SPA_PARAM_Meta,
		SPA_PARAM_META_type, SPA_POD_Id(SPA_META_Header),
		SPA_PARAM_META_size, SPA_POD_Int(sizeof(struct spa_meta_header)));
	if (pw_stream_update_params(camera->stream, params, 2) < 0)
		fail(camera, "unable to configure PipeWire buffers");
}

static void on_process(void *userdata)
{
	struct camera *camera = userdata;
	struct pw_buffer *buffer;
	struct spa_data *data;
	struct spa_meta_header *header;
	GstVideoInfo info;
	GstVideoFrame frame;
	GstSample *sample = camera->sample;

	if (!sample)
		return;
	buffer = pw_stream_dequeue_buffer(camera->stream);
	if (!buffer)
		return;
	if (buffer->buffer->n_datas < 1) {
		pw_stream_queue_buffer(camera->stream, buffer);
		fail(camera, "PipeWire supplied no video data plane");
		return;
	}
	data = &buffer->buffer->datas[0];
	if (!data->data || !data->chunk || data->maxsize < FRAME_SIZE) {
		pw_stream_queue_buffer(camera->stream, buffer);
		fail(camera, "PipeWire supplied an unmapped or undersized buffer");
		return;
	}
	if (!gst_video_info_from_caps(&info, gst_sample_get_caps(sample)) ||
	    GST_VIDEO_INFO_FORMAT(&info) != GST_VIDEO_FORMAT_YUY2 ||
	    GST_VIDEO_INFO_WIDTH(&info) != WIDTH || GST_VIDEO_INFO_HEIGHT(&info) != HEIGHT ||
	    !gst_video_frame_map(&frame, &info, gst_sample_get_buffer(sample), GST_MAP_READ)) {
		pw_stream_queue_buffer(camera->stream, buffer);
		fail(camera, "invalid or unmappable camera frame");
		return;
	}
	for (unsigned int row = 0; row < HEIGHT; row++)
		memcpy((uint8_t *)data->data + row * STRIDE,
		       (uint8_t *)GST_VIDEO_FRAME_PLANE_DATA(&frame, 0) +
		       (ptrdiff_t)row * GST_VIDEO_FRAME_PLANE_STRIDE(&frame, 0), STRIDE);
	gst_video_frame_unmap(&frame);
	data->chunk->offset = 0;
	data->chunk->size = FRAME_SIZE;
	data->chunk->stride = STRIDE;
	header = spa_buffer_find_meta_data(buffer->buffer, SPA_META_Header, sizeof(*header));
	if (header) {
		header->flags = 0;
		header->pts = pw_stream_get_nsec(camera->stream);
		header->dts_offset = 0;
		header->seq = camera->sequence++;
	}
	pw_stream_queue_buffer(camera->stream, buffer);
	gst_clear_sample(&camera->sample);
}

static void on_tick(void *userdata, uint64_t expirations)
{
	struct camera *camera = userdata;
	GstBus *bus;
	GstMessage *message;
	GstSample *sample;
	(void)expirations;
	if (!camera->pipeline)
		return;
	bus = gst_element_get_bus(camera->pipeline);
	message = gst_bus_pop_filtered(bus, GST_MESSAGE_ERROR | GST_MESSAGE_EOS);
	gst_object_unref(bus);
	if (message) {
		if (GST_MESSAGE_TYPE(message) == GST_MESSAGE_ERROR) {
			GError *error = NULL;
			char *debug = NULL;
			gst_message_parse_error(message, &error, &debug);
			fail(camera, error->message);
			if (debug)
				fprintf(stderr, "%s\n", debug);
			g_clear_error(&error);
			g_free(debug);
		} else {
			fail(camera, "capture ended unexpectedly");
		}
		gst_message_unref(message);
		return;
	}
	if (gst_app_sink_is_eos(camera->sink)) {
		fail(camera, "capture appsink ended unexpectedly");
		return;
	}
	sample = gst_app_sink_try_pull_sample(camera->sink, 0);
	if (sample) {
		camera->last_frame_time = g_get_monotonic_time();
		gst_clear_sample(&camera->sample);
		camera->sample = sample;
		if (pw_stream_trigger_process(camera->stream) < 0)
			fail(camera, "unable to trigger video delivery");
	} else if (g_get_monotonic_time() - camera->last_frame_time > 15 * G_USEC_PER_SEC) {
		fail(camera, "camera produced no frames for 15 seconds");
	}
}

static void quit(void *userdata, int signal_number)
{
	struct camera *camera = userdata;
	(void)signal_number;
	pw_main_loop_quit(camera->loop);
}

static const struct pw_stream_events events = {
	PW_VERSION_STREAM_EVENTS,
	.state_changed = on_state,
	.param_changed = on_format,
	.process = on_process,
};

int main(int argc, char **argv)
{
	struct camera camera = { .source = "icamerasrc buffer-count=7" };
	uint8_t storage[512];
	struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(storage, sizeof(storage));
	const struct spa_pod *format;
	int result;
	if (argc == 2 && !strcmp(argv[1], "--help")) {
		puts("Usage: camera-provider [--test-pattern]\n"
		     "Advertise a PipeWire camera; capture only while consumers stream.\n"
		     "--test-pattern uses videotestsrc instead of the physical sensor.");
		return 0;
	}
	if (argc == 2 && !strcmp(argv[1], "--test-pattern"))
		camera.source = "videotestsrc is-live=true";
	else if (argc != 1) {
		fprintf(stderr, "Unknown arguments; use --help\n");
		return 2;
	}
	gst_init(NULL, NULL);
	pw_init(NULL, NULL);
	camera.loop = pw_main_loop_new(NULL);
	if (!camera.loop) {
		fprintf(stderr, "Unable to create PipeWire loop\n");
		return 1;
	}
	camera.timer = pw_loop_add_timer(pw_main_loop_get_loop(camera.loop), on_tick, &camera);
	camera.idle_timer = pw_loop_add_timer(pw_main_loop_get_loop(camera.loop), on_idle, &camera);
	pw_loop_add_signal(pw_main_loop_get_loop(camera.loop), SIGINT, quit, &camera);
	pw_loop_add_signal(pw_main_loop_get_loop(camera.loop), SIGTERM, quit, &camera);
	camera.stream = pw_stream_new_simple(pw_main_loop_get_loop(camera.loop),
		"Dell IPU6 Camera", pw_properties_new(
			PW_KEY_MEDIA_CLASS, "Video/Source",
			PW_KEY_MEDIA_ROLE, "Camera",
			PW_KEY_NODE_NAME, "dell-ipu6-camera",
			PW_KEY_NODE_DESCRIPTION, "Dell IPU6 Camera",
			PW_KEY_NODE_PAUSE_ON_IDLE, "true",
			NULL), &events, &camera);
	if (!camera.timer || !camera.idle_timer || !camera.stream) {
		fprintf(stderr, "Unable to create PipeWire stream/timer\n");
		camera.result = 1;
		goto cleanup;
	}
	format = spa_pod_builder_add_object(&builder,
		SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat,
		SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
		SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
		SPA_FORMAT_VIDEO_format, SPA_POD_Id(SPA_VIDEO_FORMAT_YUY2),
		SPA_FORMAT_VIDEO_size, SPA_POD_Rectangle(&SPA_RECTANGLE(WIDTH, HEIGHT)),
		SPA_FORMAT_VIDEO_framerate, SPA_POD_Fraction(&SPA_FRACTION(FPS, 1)));
	result = pw_stream_connect(camera.stream, PW_DIRECTION_OUTPUT, PW_ID_ANY,
		PW_STREAM_FLAG_DRIVER | PW_STREAM_FLAG_MAP_BUFFERS |
		PW_STREAM_FLAG_ASYNC | PW_STREAM_FLAG_EARLY_PROCESS,
		&format, 1);
	if (result < 0) {
		fprintf(stderr, "PipeWire connection failed: %s\n", strerror(-result));
		camera.result = 1;
		goto cleanup;
	}
	pw_main_loop_run(camera.loop);
cleanup:
	camera.shutting_down = true;
	if (camera.idle_timer)
		pw_loop_update_timer(pw_main_loop_get_loop(camera.loop),
				     camera.idle_timer, NULL, NULL, false);
	if (camera.timer)
		stop_capture(&camera);
	if (camera.stream)
		pw_stream_destroy(camera.stream);
	pw_main_loop_destroy(camera.loop);
	pw_deinit();
	gst_deinit();
	return camera.result;
}

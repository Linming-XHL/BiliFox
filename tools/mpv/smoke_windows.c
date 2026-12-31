/* Exercise the actual media-kit libmpv client calls against each DLL. */
#include <mpv/client.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void check(int status, const char *what) {
    if (status < 0) {
        fprintf(stderr, "%s: %s\n", what, mpv_error_string(status));
        exit(1);
    }
}

int main(int argc, char **argv) {
    if (argc != 5) {
        fprintf(stderr, "smoke MEDIA EXPECT_VIDEO EXPECT_AUDIO EXPECT_VERSION_OR_DASH\n");
        return 2;
    }
    mpv_handle *mpv = mpv_create();
    if (!mpv) return 1;
    check(mpv_set_option_string(mpv, "config", "no"), "config");
    check(mpv_set_option_string(mpv, "vo", "null"), "vo");
    check(mpv_set_option_string(mpv, "ao", "null"), "ao");
    check(mpv_set_option_string(mpv, "hwdec", "no"), "hwdec");
    check(mpv_set_option_string(mpv, "idle", "yes"), "idle");
    check(mpv_initialize(mpv), "initialize");
    char *version = mpv_get_property_string(mpv, "mpv-version");
    const char *version_number = version;
    if (version_number && !strncmp(version_number, "mpv ", 4)) version_number += 4;
    if (version_number && *version_number == 'v') ++version_number;
    if (!version_number || (strcmp(argv[4], "-") && strcmp(version_number, argv[4]))) {
        fprintf(stderr, "Unexpected mpv version: %s\n", version ? version : "(null)");
        return 1;
    }
    printf("mpv-version=%s, API=%lx\n", version, mpv_client_api_version());
    mpv_free(version);
    if (strcmp(argv[4], "-")) {
        char *verify = mpv_get_property_string(mpv, "options/tls-verify");
        if (!verify || strcmp(verify, "yes")) {
            fprintf(stderr, "Unexpected TLS verification default\n");
            return 1;
        }
        mpv_free(verify);
    }
    // Exactly the vendored media-kit's loadfile argument order, including
    // the per-file options and insertion index introduced in mpv 0.38.
    const char *load[] = {"loadfile", argv[1], "append", "-1", "start=0", NULL};
    const char *play[] = {"playlist-play-index", "0", NULL};
    check(mpv_command(mpv, load), "loadfile append -1 extras");
    check(mpv_command(mpv, play), "playlist-play-index");
    int seen_video = 0, seen_audio = 0, ended = 0;
    for (int i = 0; i < 180; ++i) {
        mpv_event *event = mpv_wait_event(mpv, 0.25);
        int64_t width = 0, rate = 0;
        if (mpv_get_property(mpv, "video-params/w", MPV_FORMAT_INT64, &width) >= 0 && width > 0)
            seen_video = 1;
        if (mpv_get_property(mpv, "audio-params/samplerate", MPV_FORMAT_INT64, &rate) >= 0 && rate > 0)
            seen_audio = 1;
        if (event->event_id == MPV_EVENT_END_FILE) {
            mpv_event_end_file *end = event->data;
            if (end->reason != MPV_END_FILE_REASON_EOF) {
                fprintf(stderr, "unexpected EOF reason=%d error=%d\n", end->reason, end->error);
                return 1;
            }
            ended = 1;
            break;
        }
    }
    mpv_terminate_destroy(mpv);
    printf("media=%s video=%d audio=%d ended=%d\n", argv[1], seen_video, seen_audio, ended);
    return !(ended && seen_video == atoi(argv[2]) && seen_audio == atoi(argv[3]));
}

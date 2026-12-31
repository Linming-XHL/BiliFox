/* Tests the public libmpv API used by BiliFox on an Android emulator. */
#include <mpv/client.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

static void check(int status, const char *what) {
    if (status < 0) {
        fprintf(stderr, "%s: %s\n", what, mpv_error_string(status));
        exit(1);
    }
}

int main(int argc, char **argv) {
    if (argc < 4 || argc > 8) {
        fprintf(stderr, "usage: smoke MEDIA EXPECT_VIDEO EXPECT_AUDIO [append|replace] [CA_FILE|-] [ok|error] [VERSION]\n");
        return 2;
    }
    const int append = argc > 4 && strcmp(argv[4], "append") == 0;
    const int expect_error = argc > 6 && strcmp(argv[6], "error") == 0;
    mpv_handle *mpv = mpv_create();
    if (!mpv) return 1;
    check(mpv_set_option_string(mpv, "config", "no"), "config");
    check(mpv_set_option_string(mpv, "vo", "null"), "vo");
    check(mpv_set_option_string(mpv, "ao", "null"), "ao");
    check(mpv_set_option_string(mpv, "hwdec", "no"), "hwdec");
    check(mpv_set_option_string(mpv, "idle", "yes"), "idle");
    if (argc > 5 && strcmp(argv[5], "-") != 0)
        check(mpv_set_option_string(mpv, "tls-ca-file", argv[5]), "tls-ca-file");
    // Do not override tls-verify: the upgraded engine must verify by default.
    check(mpv_initialize(mpv), "initialize");
    char *version = mpv_get_property_string(mpv, "mpv-version");
    if (!version || (argc > 7 && !strstr(version, argv[7]))) {
        fprintf(stderr, "unexpected mpv version: %s\n", version ? version : "(null)");
        return 1;
    }
    printf("mpv version: %s (API %lu)\n", version, mpv_client_api_version());
    mpv_free(version);
    if (argc > 5 && strcmp(argv[5], "-") != 0) {
        int verified = 0;
        check(mpv_get_property(mpv, "options/tls-verify", MPV_FORMAT_FLAG, &verified), "tls-verify");
        if (!verified) {
            fprintf(stderr, "TLS certificate verification is disabled\n");
            return 1;
        }
    }
    if (append) {
        // Actual media-kit _add() convention (API >= 2.3).
        const char *load[] = {"loadfile", argv[1], "append", "-1", "start=0,end=1", NULL};
        const char *play[] = {"playlist-play-index", "0", NULL};
        check(mpv_command(mpv, load), "loadfile append");
        check(mpv_command(mpv, play), "playlist-play-index");
    } else {
        const char *load[] = {"loadfile", argv[1], "replace", NULL};
        check(mpv_command(mpv, load), "loadfile replace");
    }
    int seen_video = 0, seen_audio = 0, ended = 0, failed = 0;
    for (int i = 0; i < 180; ++i) {
        mpv_event *event = mpv_wait_event(mpv, 0.25);
        int64_t width = 0, rate = 0;
        if (mpv_get_property(mpv, "video-params/w", MPV_FORMAT_INT64, &width) >= 0 && width > 0)
            seen_video = 1;
        if (mpv_get_property(mpv, "audio-params/samplerate", MPV_FORMAT_INT64, &rate) >= 0 && rate > 0)
            seen_audio = 1;
        if (event->event_id == MPV_EVENT_END_FILE) {
            mpv_event_end_file *end = event->data;
            if (expect_error && end->reason == MPV_END_FILE_REASON_ERROR && end->error < 0) {
                failed = 1;
                break;
            }
            if (end->reason != MPV_END_FILE_REASON_EOF) {
                fprintf(stderr, "unexpected EOF reason=%d error=%d\n", end->reason, end->error);
                return 1;
            }
            ended = 1;
            break;
        }
    }
    mpv_terminate_destroy(mpv);
    printf("media=%s video=%d audio=%d ended=%d failed=%d\n",
           argv[1], seen_video, seen_audio, ended, failed);
    if (expect_error)
        return !(failed && !seen_video && !seen_audio && !ended);
    return !(ended && seen_video == atoi(argv[2]) && seen_audio == atoi(argv[3]));
}

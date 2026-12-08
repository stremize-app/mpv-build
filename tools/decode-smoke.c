/*
 * Minimal FFmpeg decode smoke test.
 * Usage: decode-smoke [-n frames] [-c decoder_name] <input>
 * Exit 0 if at least one video frame is decoded.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/avutil.h>
#include <libavutil/error.h>

static void usage(const char *argv0) {
    fprintf(stderr, "Usage: %s [-n frames] [-c decoder] <input>\n", argv0);
}

int main(int argc, char **argv) {
    const char *input = NULL;
    const char *force_decoder = NULL;
    int max_frames = 30;
    int i;

    for (i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "-n") && i + 1 < argc) {
            max_frames = atoi(argv[++i]);
        } else if (!strcmp(argv[i], "-c") && i + 1 < argc) {
            force_decoder = argv[++i];
        } else if (!strcmp(argv[i], "-h") || !strcmp(argv[i], "--help")) {
            usage(argv[0]);
            return 0;
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "unknown option: %s\n", argv[i]);
            usage(argv[0]);
            return 2;
        } else {
            input = argv[i];
        }
    }

    if (!input) {
        usage(argv[0]);
        return 2;
    }

    AVFormatContext *fmt = NULL;
    AVCodecContext *dec_ctx = NULL;
    AVPacket *pkt = NULL;
    AVFrame *frame = NULL;
    int video_stream = -1;
    int decoded = 0;
    int ret;
    char errbuf[AV_ERROR_MAX_STRING_SIZE];

    ret = avformat_open_input(&fmt, input, NULL, NULL);
    if (ret < 0) {
        av_strerror(ret, errbuf, sizeof(errbuf));
        fprintf(stderr, "open_input failed: %s\n", errbuf);
        return 1;
    }

    ret = avformat_find_stream_info(fmt, NULL);
    if (ret < 0) {
        av_strerror(ret, errbuf, sizeof(errbuf));
        fprintf(stderr, "find_stream_info failed: %s\n", errbuf);
        goto fail;
    }

    video_stream = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (video_stream < 0) {
        fprintf(stderr, "no video stream\n");
        goto fail;
    }

    {
        AVStream *st = fmt->streams[video_stream];
        const AVCodec *codec = NULL;

        if (force_decoder) {
            codec = avcodec_find_decoder_by_name(force_decoder);
            if (!codec) {
                fprintf(stderr, "decoder not found: %s\n", force_decoder);
                goto fail;
            }
        } else {
            codec = avcodec_find_decoder(st->codecpar->codec_id);
            if (!codec) {
                fprintf(stderr, "no decoder for codec_id %d\n", st->codecpar->codec_id);
                goto fail;
            }
        }

        dec_ctx = avcodec_alloc_context3(codec);
        if (!dec_ctx)
            goto fail;

        ret = avcodec_parameters_to_context(dec_ctx, st->codecpar);
        if (ret < 0)
            goto fail;

        ret = avcodec_open2(dec_ctx, codec, NULL);
        if (ret < 0) {
            av_strerror(ret, errbuf, sizeof(errbuf));
            fprintf(stderr, "avcodec_open2(%s) failed: %s\n", codec->name, errbuf);
            goto fail;
        }

        printf("decoder=%s codec_id=%d %dx%d\n",
               codec->name,
               st->codecpar->codec_id,
               dec_ctx->width,
               dec_ctx->height);
    }

    pkt = av_packet_alloc();
    frame = av_frame_alloc();
    if (!pkt || !frame)
        goto fail;

    while (decoded < max_frames && av_read_frame(fmt, pkt) >= 0) {
        if (pkt->stream_index != video_stream) {
            av_packet_unref(pkt);
            continue;
        }

        ret = avcodec_send_packet(dec_ctx, pkt);
        av_packet_unref(pkt);
        if (ret < 0) {
            av_strerror(ret, errbuf, sizeof(errbuf));
            fprintf(stderr, "send_packet failed: %s\n", errbuf);
            goto fail;
        }

        while (ret >= 0 && decoded < max_frames) {
            ret = avcodec_receive_frame(dec_ctx, frame);
            if (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF)
                break;
            if (ret < 0) {
                av_strerror(ret, errbuf, sizeof(errbuf));
                fprintf(stderr, "receive_frame failed: %s\n", errbuf);
                goto fail;
            }
            decoded++;
            av_frame_unref(frame);
        }
    }

    /* Flush */
    avcodec_send_packet(dec_ctx, NULL);
    while (decoded < max_frames) {
        ret = avcodec_receive_frame(dec_ctx, frame);
        if (ret < 0)
            break;
        decoded++;
        av_frame_unref(frame);
    }

    printf("decoded_frames=%d\n", decoded);

    av_frame_free(&frame);
    av_packet_free(&pkt);
    avcodec_free_context(&dec_ctx);
    avformat_close_input(&fmt);

    if (decoded < 1) {
        fprintf(stderr, "no frames decoded\n");
        return 1;
    }
    return 0;

fail:
    av_frame_free(&frame);
    av_packet_free(&pkt);
    avcodec_free_context(&dec_ctx);
    avformat_close_input(&fmt);
    return 1;
}

[![GPL 3.0](https://hbhbnr.github.io/badges/license-GPL--3.0-blue.svg)](LICENSE)
[![GitHub Workflow Status](https://github.com/hbhbnr/binary2video/actions/workflows/codequality.yml/badge.svg)](https://github.com/hbhbnr/binary2video/actions/workflows/codequality.yml)

# binary2video
Convert binary files to videos and back, with the help of [FFmpeg](https://ffmpeg.org/). Supports h.264, VP9, FFV1 level 1 and 3 video codecs, all lossless.

This fork:
* **defaults to lossless h.264** (`libx264rgb`, qp 0). Unlike VP9 (the upstream default), these videos survive LinkedIn messaging uploads byte-for-byte; LinkedIn re-encodes VP9 lossily (H.264 4:2:0, crf 28), which destroys the data, and rejects FFV1;
* **takes only the input file**. The output is written next to it with the same name and a different extension, and `video2binary` restores the original file name (stored by gzip inside the video);
* **runs on macOS and Linux** (finds `ffmpeg`/`gzip` in `PATH`, no GNU-only `stat`/`mktemp`/`md5sum`);
* **never overwrites** an existing file;
* **splits directories** into videos of at most 9 MB, and puts them back together.

## Usage

### binary2video

```
binary2video [-f fps] [-w width] [-h height] [-c codec] [-v] (infile | directory)

-f fps      Set framerate, i.e. frames per second; default 1.

-w width    Set width, default 320.

-h height   Set height, default 240.

-c codec    Set video codec: h264, vp9, ffv1, or ffv1l3. Default is h264.

-v          Be verbose.

infile      The binary file to convert. The video is written next to it with the
            extension replaced: foo.zip -> foo.mp4 (h264, vp9) or foo.mkv (ffv1,
            ffv1l3). The path of the video is printed on success.

directory   Split a whole directory into videos: foo/ -> foo.videos/.
```

### video2binary

```
video2binary [-v] (infile | folder)

-v          Be verbose.

infile      The video file to restore from. The original file is written next to
            it under its original name (foo.mp4 -> foo.zip), even if the video was
            renamed. If the video carries no name, the extension is dropped
            (foo.mp4 -> foo). The path of the restored file is printed on success.

folder      A folder with the videos of one or more directories. Each directory is
            restored inside it: foo.videos/ -> foo.videos/foo/.
```

Both refuse to overwrite an existing file; move or delete it first.

## Installation

Install FFmpeg (macOS: `brew install ffmpeg`, Debian/Ubuntu: `apt install ffmpeg`), then copy `binary2video` and `video2binary` to a directory in your `PATH`, for example `/usr/local/bin/`, and make them executable.

## Examples

### Basic example

Encode `backup.zip` into `backup.mp4` with default settings (lossless h.264):

    binary2video backup.zip

Send `backup.mp4` somewhere, then on the other side restore `backup.zip` from it:

    video2binary backup.mp4

Verify the original and the restored file are identical (macOS: `md5`, Linux: `md5sum`).

### Directories

    binary2video my-repo            # writes my-repo.videos/
    video2binary my-repo.videos     # restores my-repo.videos/my-repo/

`.git`, and every other top-level directory over 9 MB (such as `node_modules`), gets its own
group of videos. Everything else shares one group. A group is a `.tgz`, cut into as many
videos as it needs, for example:

    my-repo.0001-of-0004.git.1-of-2.mp4
    my-repo.0002-of-0004.git.2-of-2.mp4
    my-repo.0003-of-0004.node_modules.1-of-1.mp4
    my-repo.0004-of-0004.files.1-of-1.mp4

Everything is included, also ignored files and secrets such as `.env`.

These names are stored inside the videos too, so restoring works when a download renamed
them, and unrelated videos in the folder are skipped. All videos of a directory are needed:
if one is missing or was re-encoded, `video2binary` says which and restores nothing.

A video holds about 5.6 MB of compressed data, because lossless h.264 makes such data
about 1.57 times larger.

### Example with parameters

Encode [KeePass-2.56.zip](https://keepass.info/) with 0.5 frames per second and a
640 x 360 pixel frame size into `KeePass-2.56.mp4`:

    binary2video -f 0.5 -w 640 -h 360 KeePass-2.56.zip

Encode with FFV1 into `KeePass-2.56.mkv`:

    binary2video -c ffv1 KeePass-2.56.zip

## Compatibility matrix

| Container vs. Codec | **h264** | **vp9** | **ffv1** | **ffv1l3** |
|--------------------:|:--------:|:-------:|:--------:|:----------:|
| **.mp4**            | ✓ (default) | ✓    |          |            |
| **.webm**           |          | ✓       |          |            |
| **.avi**            | ✓        | ✓       | ✓        | ✓          |
| **.mkv**            | ✓        | ✓       | ✓        | ✓          |

This fork picks the container from the codec: `.mp4` for h264 and vp9, `.mkv` for ffv1 and ffv1l3.

## Internal process

### Conversion from binary file to video file
1. Compress original binary file with `gzip` to wrap the file into an archive with
minimal compression. This adds checksums and the original file size.
2. If needed, pad the compressed file with zero bytes to align with the next full video frame. Padding is calculated depending on the used frame size and bit depth.
The framerate is not relevant.
3. Read padded data with FFmpeg using the `rawvideo` demuxer with 24 bit depth and write it to a video container, encoded with one of the lossless video encoders.

### Conversion from video file to binary file
1. Read video data with FFmpeg. Frame size and bit depth are taken from the container
automatically.
2. Write data with the `rawvideo` demuxer with 24 bit depth to a compressed file. The compressed file contains the padding data which has been added to align with the next
full video frame before.
3. Uncompress the compressed data with `gzip` to restore the original binary file.
The padding data is automatically ignored because the archive contains the original
file size.

## Unit testing
The unit tests need the [Bash Automated Testing System](https://github.com/bats-core/bats-core).

Run the unit tests with

    bats test/test.bats

## References
* FFmpeg Formats Documentation: [Demuxers - rawvideo](https://ffmpeg.org/ffmpeg-formats.html#rawvideo)
* FFmpeg FFV1: [FFV1 encoding cheatsheet](https://trac.ffmpeg.org/wiki/Encode/FFV1)
* AntumDeluge: [List of Lossless FFmpeg Video Encoders](https://antumdeluge.wordpress.com/lossless-ffmpeg-video-encoders/)
* Fufu Fang: [Converting-Arbitrary-Data-To-Video](https://github.com/fangfufu/Converting-Arbitrary-Data-To-Video)

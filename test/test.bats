setup() {
    src="$BATS_TEST_TMPDIR/src"
    out="$BATS_TEST_TMPDIR/out"
    mkdir -p "$src" "$out"
}

# roundtrip <file> <expected video extension> [binary2video options...]
# Encodes a copy of <file>, moves the video to a clean directory, decodes it
# there and checks the restored file has the original name and content.
roundtrip() {
    local file="$1" ext="$2"
    shift 2
    local name stem
    name=$(basename "$file")
    stem="${name%.*}"
    [ -n "$stem" ] || stem="$name"
    cp "$file" "$src/$name"

    run ./binary2video "$@" "$src/$name"
    [ "$status" -eq 0 ]
    [ "${lines[${#lines[@]}-1]}" = "$src/$stem.$ext" ]
    [ -f "$src/$stem.$ext" ]

    mv "$src/$stem.$ext" "$out/"
    run ./video2binary "$out/$stem.$ext"
    [ "$status" -eq 0 ]
    [ "${lines[${#lines[@]}-1]}" = "$out/$name" ]
    cmp "$file" "$out/$name"
}

@test "can run binary2video" {
    run ./binary2video
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" == "Usage:"* ]]
}

@test "can run binary2video --help" {
    run ./binary2video --help
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == "Usage:"* ]]
}

@test "can run video2binary" {
    run ./video2binary
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" == "Usage:"* ]]
}

@test "can run video2binary --help" {
    run ./video2binary --help
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == "Usage:"* ]]
}

@test "binary2video rejects a second (output) argument" {
    run ./binary2video LICENSE "$out/LICENSE.mp4"
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" == "Usage:"* ]]
}

@test "default codec is lossless h264 (libx264rgb) in .mp4" {
    cp test/42.txt "$src/"
    run ./binary2video "$src/42.txt"
    [ "$status" -eq 0 ]
    run ffprobe -v error -show_entries stream=codec_name,pix_fmt -of csv=p=0 "$src/42.mp4"
    [ "$output" = "h264,gbrp" ]
}

@test "default roundtrip LICENSE" {
    roundtrip LICENSE mp4
}

@test "default roundtrip test/9.txt" {
    roundtrip test/9.txt mp4
}

@test "default roundtrip test/42.txt" {
    roundtrip test/42.txt mp4
}

@test "default roundtrip test/16777216.txt" {
    roundtrip test/16777216.txt mp4
}

@test "default roundtrip 'test/filename with spaces.txt'" {
    roundtrip 'test/filename with spaces.txt' mp4
}

@test "default roundtrip 'test/filename with (brackets).txt'" {
    roundtrip 'test/filename with (brackets).txt' mp4
}

@test "roundtrip a zip file" {
    (cd test && zip -q "$src/archive.zip" 9.txt 42.txt)
    cp "$src/archive.zip" "$BATS_TEST_TMPDIR/archive.zip"
    rm "$src/archive.zip"
    roundtrip "$BATS_TEST_TMPDIR/archive.zip" mp4
}

@test "roundtrip a file without extension" {
    cp LICENSE "$BATS_TEST_TMPDIR/noext"
    roundtrip "$BATS_TEST_TMPDIR/noext" mp4
}

@test "roundtrip a multi-frame file with non-default size and fps" {
    head -c 700000 /dev/urandom > "$BATS_TEST_TMPDIR/random.bin"
    roundtrip "$BATS_TEST_TMPDIR/random.bin" mp4 -f 0.5 -w 640 -h 360
}

@test "roundtrip LICENSE with vp9" {
    roundtrip LICENSE mp4 -c vp9
}

@test "roundtrip LICENSE with ffv1" {
    roundtrip LICENSE mkv -c ffv1
}

@test "roundtrip LICENSE with ffv1l3" {
    roundtrip LICENSE mkv -c ffv1l3
}

@test "renamed video still restores the original file name" {
    cp test/42.txt "$src/"
    ./binary2video "$src/42.txt"
    mv "$src/42.mp4" "$out/renamed.mp4"
    run ./video2binary "$out/renamed.mp4"
    [ "$status" -eq 0 ]
    cmp test/42.txt "$out/42.txt"
}

@test "binary2video refuses to overwrite an existing video" {
    cp test/42.txt "$src/"
    echo keep > "$src/42.mp4"
    run ./binary2video "$src/42.txt"
    [ "$status" -eq 5 ]
    [ "$(cat "$src/42.mp4")" = keep ]
}

@test "binary2video refuses to overwrite its own input" {
    cp LICENSE "$src/LICENSE.mp4"
    run ./binary2video "$src/LICENSE.mp4"
    [ "$status" -eq 5 ]
    cmp LICENSE "$src/LICENSE.mp4"
}

@test "video2binary refuses to overwrite an existing file" {
    cp test/42.txt "$src/"
    ./binary2video "$src/42.txt"
    echo keep > "$src/42.txt"
    run ./video2binary "$src/42.mp4"
    [ "$status" -eq 5 ]
    [ "$(cat "$src/42.txt")" = keep ]
}

@test "video2binary reports a lossily re-encoded video" {
    cp LICENSE "$src/"
    ./binary2video "$src/LICENSE"
    ffmpeg -v error -i "$src/LICENSE.mp4" -c:v libx264 -pix_fmt yuv420p -crf 28 "$out/lossy.mp4"
    run ./video2binary "$out/lossy.mp4"
    [ "$status" -eq 7 ]
    [[ "$output" == *"re-encoded"* ]]
    [ ! -e "$out/LICENSE" ]
    [ ! -e "$out/lossy" ]
}

# make a directory of about 21 MB with awkward contents in "$src/$1"
make_project() {
    local d="$src/$1"
    mkdir -p "$d/.git/objects" "$d/node_modules/a" "$d/sub dir/empty"
    head -c 7000000 /dev/urandom > "$d/.git/objects/pack"
    head -c 13000000 /dev/urandom > "$d/node_modules/a/blob"
    echo hidden > "$d/.env"
    echo x > "$d/-dash file.txt"
    printf '#!/bin/sh\n' > "$d/sub dir/run.sh"
    chmod 755 "$d/sub dir/run.sh"
    ln -s 'sub dir/run.sh' "$d/link"
}

@test "directory roundtrip: own chunks for .git and big directories, 9 MB limit, renamed videos" {
    make_project "my proj.v1"
    run ./binary2video "$src/my proj.v1/"
    [ "$status" -eq 0 ]
    [ "$output" = "$src/my proj.v1.videos" ]
    # .git: 2 chunks, node_modules: 3, everything else: 1
    [ "$(find "$output" -name '*.git.*-of-2.mp4' | wc -l)" -eq 2 ]
    [ "$(find "$output" -name '*.node_modules.*-of-3.mp4' | wc -l)" -eq 3 ]
    [ "$(find "$output" -name '*.files.1-of-1.mp4' | wc -l)" -eq 1 ]
    [ "$(find "$output" -type f -size +9000000c | wc -l)" -eq 0 ]

    # LinkedIn-style names, in an order unrelated to the chunks
    local i=9 f
    for f in "$output"/*; do mv "$f" "$out/download_$i.mp4"; i=$((i - 1)); done
    cp "$out/download_9.mp4" "$out/download_9 (1).mp4"   # downloaded twice
    echo unrelated > "$out/holiday.mp4"
    run ./video2binary "$out"
    [ "$status" -eq 0 ]
    [ "${lines[${#lines[@]}-1]}" = "$out/my proj.v1" ]
    diff -r "$src/my proj.v1" "$out/my proj.v1"
    [ -x "$out/my proj.v1/sub dir/run.sh" ]
    [ -d "$out/my proj.v1/sub dir/empty" ]
    [ "$(readlink "$out/my proj.v1/link")" = 'sub dir/run.sh' ]
    [ -z "$(find "$out" -name '.video2binary*')" ]
}

@test "a missing video is reported and nothing is restored" {
    mkdir -p "$src/p/.git"
    echo a > "$src/p/.git/HEAD"
    echo b > "$src/p/b"
    ./binary2video "$src/p"
    rm "$src/p.videos/"*0002-of-0002*
    run ./video2binary "$src/p.videos"
    [ "$status" -eq 8 ]
    [[ "$output" == *"missing or damaged videos: 2 (of 2)"* ]]
    [ ! -e "$src/p.videos/p" ]
}

@test "restores several directories, including dotted names, from one folder" {
    mkdir "$src/.dot" "$src/b"
    echo 1 > "$src/.dot/x"
    echo 2 > "$src/b/y"
    ./binary2video "$src/.dot"
    ./binary2video "$src/b"
    mv "$src/.dot.videos/".dot* "$out/dot.mp4"
    mv "$src/b.videos/"* "$out/"
    run ./video2binary "$out"
    [ "$status" -eq 0 ]
    diff -r "$src/.dot" "$out/.dot"
    diff -r "$src/b" "$out/b"
}

@test "refuses an empty directory and existing output directories" {
    mkdir "$src/d"
    run ./binary2video "$src/d"
    [ "$status" -eq 4 ]
    echo 1 > "$src/d/x"
    ./binary2video "$src/d"
    run ./binary2video "$src/d"
    [ "$status" -eq 5 ]
    ./video2binary "$src/d.videos"
    run ./video2binary "$src/d.videos"
    [ "$status" -eq 5 ]
}

@test "a folder without directory chunks is an error" {
    run ./video2binary "$out"
    [ "$status" -eq 7 ]
}

#!/usr/bin/env Rscript
#
# Remake the poster thumbnail for an existing walkthrough video (the recorder
# makes it on its own after each run).
#
# Usage: Rscript thumbnail.R <video.mp4> [out.png]
#   out.png defaults to video-thumbnail.png next to the video.
# Requires ffmpeg and the magick R package.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript thumbnail.R <video.mp4> [out.png]")
script_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])))
source(file.path(script_dir, "lib", "finish.R"))
video <- normalizePath(args[[1]], mustWork = TRUE)
out <- if (length(args) >= 2) args[[2]] else file.path(dirname(video), "video-thumbnail.png")
make_thumbnail(video, out)
cat("Thumbnail saved:", normalizePath(out), "\n")

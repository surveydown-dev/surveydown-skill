# Turning a raw screen capture into the published video and its poster.

# Compress a 2560x1440 capture to 1080p for the web: CRF 25 keeps text sharp,
# and faststart puts the index first so a browser can start playing before the
# whole file arrives. This keeps a walkthrough well under jsDelivr's 20 MB limit
# per file. Same keyframe spacing as the capture, for previews that seek.
compress_video <- function(raw, out, fps = 30) {
  tmp <- paste0(out, ".part.mp4")
  keyint <- max(1, round(fps / 2))
  status <- system2("ffmpeg", c(
    "-y", "-loglevel", "error", "-i", shQuote(raw),
    "-vf", "scale=1920:-2:flags=lanczos", "-c:v", "libx264", "-preset", "medium",
    "-crf", "25", "-pix_fmt", "yuv420p", "-g", keyint, "-keyint_min", keyint,
    "-sc_threshold", "0", "-movflags", "+faststart", "-an", shQuote(tmp)
  ))
  if (status != 0 || !file.exists(tmp)) {
    unlink(tmp)
    stop("ffmpeg could not compress ", raw)
  }
  file.rename(tmp, out)
  invisible(out)
}

# The poster a README links to the video with: the opening frame at 1280x720
# and a play button over its center.
make_thumbnail <- function(video, out, at = 0) {
  frame <- tempfile(fileext = ".png")
  on.exit(unlink(frame))
  status <- system2("ffmpeg", c(
    "-y", "-loglevel", "error", "-ss", format(at), "-i", shQuote(video),
    "-frames:v", "1", "-vf", "scale=1280:720:flags=lanczos", shQuote(frame)
  ))
  if (status != 0 || !file.exists(frame)) stop("ffmpeg could not read a frame from ", video)
  img <- magick::image_draw(magick::image_read(frame))
  cx <- 640; cy <- 360; r <- 72
  graphics::symbols(cx, cy, circles = r, inches = FALSE, add = TRUE,
                    bg = grDevices::rgb(0, 0, 0, 150 / 255),
                    fg = grDevices::rgb(1, 1, 1, 210 / 255), lwd = 4)
  # Pointing right, set a little right of center so it looks centered.
  graphics::polygon(cx + c(-20, -20, 36), cy + c(-38, 38, 0),
                    col = grDevices::rgb(1, 1, 1, 235 / 255), border = NA)
  grDevices::dev.off()
  magick::image_write(img, out, format = "png")
  invisible(out)
}

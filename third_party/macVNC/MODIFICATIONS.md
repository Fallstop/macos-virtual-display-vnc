# Modifications to macVNC

This is a vendored copy of [LibVNC/macVNC](https://github.com/LibVNC/macVNC)
(GPL-2.0) with local modifications. Per the GPL, the changes are noted here.

All changes are in `src/mac.m`:

1. **`-displayid <id>`** - select the captured display by exact
   `CGDirectDisplayID` instead of a positional index. Robust against index
   races when displays appear/disappear (e.g. a virtual display being created).

2. **`-rfbport <port>`** - set the RFB listen port from the command line.

3. **`-passwd <password>`** - require VNC password authentication (classic VNC
   auth; first 8 characters are significant). Omitting it serves with no auth.

4. **Stride-correct frame copy** - the ScreenCaptureKit frame handler previously
   did a single flat `memcpy` of `width*height*4`, ignoring the per-row padding
   that ScreenCaptureKit applies (CVPixelBuffer rows are padded to a 64-byte
   boundary). For widths whose `width*4` is not 64-aligned (e.g. 1620px) this
   sheared the image. Replaced with a row-by-row copy honouring
   `CVPixelBufferGetBytesPerRow`.

Upstream license (GPL-2.0) is unchanged; see `COPYING`.

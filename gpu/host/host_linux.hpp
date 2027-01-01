// SPDX-License-Identifier: GPL-3.0-or-later

// What gpu-host has in place of display_out.hpp on a Linux host (the Docker
// image), where there is neither an app to show the panel's pictures as the buffers they were
// drawn in (AImageReader, AHardwareBuffer, the display link) nor a performance hint session
// (APerformanceHint).
//
// Without a display gpu-host is what it is for an Android build started without --display:
// Host::present answers kIOReturnUnsupported, so ikernel takes the picture the caller's way, from
// the surface's own memory, and sends it down the panel link. The GPU draws into that memory in
// place (--surface-ram), so the picture holds what the GPU drew.
//
// The class has every member gpu-host.cpp names on display_out.hpp's, so that the host's code
// stays one: none is reached, because start() fails and the host is given no display.
#pragma once
#include <stdint.h>

#include <chrono>
#include <string>

#include "gpu_link.h"

#include "display_link.h"
#include "display_pace.hpp"
#include "swap_images.hpp"

class DisplayOut {
 public:
  static constexpr uint64_t kLowRamBytes = 13ULL << 29;  // as display_out.hpp
  using Shown = idroid::gpulink::Shown;
  using ShowingFn = void (*)(void* ctx, bool showing, bool defers_color);

  explicit DisplayOut(void (*)(const char* fmt, ...)) {}
  // Never starts: there is nothing to show the pictures in, so the host runs with no display.
  bool start(uint32_t, uint32_t, const std::string&) { return false; }
  uint32_t width() const { return 0; }
  uint32_t height() const { return 0; }
  int64_t display_period_ns() const { return 0; }
  bool showing() const { return false; }
  bool wait_until_showing(std::chrono::milliseconds, bool* still_hidden = nullptr) {
    if (still_hidden) *still_hidden = true;
    return false;
  }
  void set_release_callback(DisplayPace::ReleaseFn, void*, DisplayPace::AdmitFn = nullptr) {}
  bool defers_color() const { return false; }
  void set_showing_callback(ShowingFn, void*) {}
  bool defer_release(uint64_t, uint64_t, uint64_t) { return false; }
  void begin_unname(uint64_t) {}
  void end_unname(uint64_t) {}
  void note_presented(uint32_t, uint64_t = 0, const DisplayColorState& = {}) {}
  void forget_presented(uint32_t) {}
  void note_drawn(uint32_t) {}
  int take_shown(Shown*, int, uint64_t, unsigned) { return 0; }
  void hide() {}
};

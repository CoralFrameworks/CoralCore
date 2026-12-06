/*
 * Copyright (C) 2026 The Coral Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#ifndef CORAL_CORE_FRAMESURFACE_H
#define CORAL_CORE_FRAMESURFACE_H

#include <cstdint>

namespace coral {

/**
 * The kind of platform object a `FrameSurface` names.
 *
 * The value is a hint, not a capability: an implementation may leave it `Unknown` and let the
 * consumer that knows the platform interpret `getInstance()`. A consumer that imports the platform
 * handle into a rendering device uses it to choose the import path without a platform switch of its
 * own.
 */
enum class FrameSurfaceKind : uint8_t {
  /** The implementation does not describe its handle. */
  Unknown = 0,
  /** An Apple `IOSurfaceRef`. */
  IOSurface,
  /** An Apple `CVPixelBufferRef`. */
  CVPixelBuffer,
  /** A Direct3D 11 `ID3D11Texture2D*`. */
  Direct3D11Texture,
  /** An Android `AHardwareBuffer*`. */
  AndroidHardwareBuffer,
  /** A platform GL texture name. */
  OpenGlTexture,
  /** A Vulkan `VkImage`. */
  VulkanImage,
  /** A platform window a decoder presents into directly (`ANativeWindow*`, `HWND`). */
  NativeWindow,
};

/**
 * The platform frame transport a producer renders into and a consumer samples.
 *
 * This is the part of a surface both CoralMedia (a decoder or an effect graph writes frames) and
 * CoralUI (a view samples them) need. It deliberately names only the opaque platform handle,
 * its lifetime and its size; pixel formats belong to `graphics::ColorType` and the codec's own format
 * types, and a consumer-sampled queue belongs to CoralMedia's `VideoSurface`.
 *
 * `CoralMedia`'s `VideoSurface` derives from this interface, so a `VideoSurface` can be handed to a
 * `coral::view::FrameTexture` without making the view layer depend on CoralMedia.
 *
 * ## Threading
 *
 * The interface is not thread-safe by itself. The caller that owns the surface defines the threading
 * contract; a decoder's surface is typically written on the decode thread and read on the compositor
 * thread, with the hand-off handled by the consumer (a fence, a queue or a ring).
 */
class FrameSurface {
 public:
  virtual ~FrameSurface() = default;

  FrameSurface() = default;
  FrameSurface(const FrameSurface&) = delete;
  FrameSurface& operator=(const FrameSurface&) = delete;

  /** The platform handle, borrowed for the duration of the call. Null when the surface is invalid. */
  [[nodiscard]] virtual void* getInstance() const = 0;

  /** Whether the surface still names a usable platform object. */
  [[nodiscard]] virtual bool isValid() const = 0;

  /**
   * Tells a consumer-backed surface how large the frames are going to be.
   *
   * A surface with a fixed platform size ignores it; a queue-backed surface remembers it so its
   * consumer can allocate the right attachments before the first frame arrives.
   */
  virtual void setDefaultBufferSize(int width, int height) {
    (void) width;
    (void) height;
  }

  /**
   * Whether the consumer of this surface samples its frames itself.
   *
   * The two consumers want opposite things from the producer. A surface the platform presents (a
   * `SurfaceView`) shows a frame when the frame is due, so the producer holds it until then. A
   * surface a GPU consumer samples is the other way round: the frame has to be queued before it can
   * be sampled, so the producer renders it as soon as it is decoded. The default answers for the
   * platform's own presentation.
   */
  [[nodiscard]] virtual bool isSampledByConsumer() const { return false; }

  /** The kind of platform handle `getInstance()` returns. */
  [[nodiscard]] virtual FrameSurfaceKind kind() const { return FrameSurfaceKind::Unknown; }

  /** Releases the caller's reference. Safe to call more than once. */
  virtual void release() = 0;
};

} // namespace coral

#endif // CORAL_CORE_FRAMESURFACE_H

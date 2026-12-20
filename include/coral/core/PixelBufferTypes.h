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

#ifndef CORAL_CORE_PIXEL_BUFFER_TYPES_H
#define CORAL_CORE_PIXEL_BUFFER_TYPES_H

#include <cstdint>

namespace coral {

/**
 * Where the pixels of a PixelBuffer are stored.
 *
 * This header is the single definition of the storage and capability vocabulary shared by
 * CoralMedia and CoralGraphics. It deliberately uses only fixed-width integers and no platform
 * headers, so either side can include it without depending on the other.
 *
 * A storage type is diagnostic: it says where the pixels live, never which pixel layout they
 * hold. A consumer must ask {@link PixelBufferInfo::format} and the capabilities instead.
 */
enum class PixelBufferStorageType : uint8_t {
  Cpu,
  D3D11Texture,
  MetalTexture,
  OpenGLTexture,
  VulkanImage,
  AndroidHardwareBuffer,
  IOSurface,
  OHNativeBuffer,
  LinuxDmaBuf,
  NativeSurface,
};

/** The kind of opaque native handle a storage exposes through nativeHandle(). */
enum class PixelBufferNativeHandleKind : uint8_t {
  None,
  D3D11Texture2D,
  MetalTexture,
  OpenGLTexture,
  VulkanImage,
  AndroidHardwareBuffer,
  IOSurface,
  OHNativeBuffer,
  LinuxDmaBuf,
  NativeSurface,
};

/** What a consumer may do with a PixelBuffer without a conversion. */
enum class PixelBufferStorageCapability : uint32_t {
  CpuRead = 1u << 0,
  CpuWrite = 1u << 1,
  TextureSample = 1u << 2,
  TextureRender = 1u << 3,
  Transfer = 1u << 4,
  KeyedMutex = 1u << 5,
};

constexpr PixelBufferStorageCapability operator|(
  const PixelBufferStorageCapability a, const PixelBufferStorageCapability b) {
  return static_cast<PixelBufferStorageCapability>(
    static_cast<uint32_t>(a) | static_cast<uint32_t>(b));
}

constexpr PixelBufferStorageCapability operator&(
  const PixelBufferStorageCapability a, const PixelBufferStorageCapability b) {
  return static_cast<PixelBufferStorageCapability>(
    static_cast<uint32_t>(a) & static_cast<uint32_t>(b));
}

constexpr bool hasPixelBufferCapability(
  const PixelBufferStorageCapability value, const PixelBufferStorageCapability wanted) {
  return (static_cast<uint32_t>(value) & static_cast<uint32_t>(wanted)) ==
         static_cast<uint32_t>(wanted);
}

/**
 * Maps a storage to the handle kind it normally exposes.
 *
 * The two enums are separate because a storage type is a property of the pixels while a handle
 * kind names the API object the consumer imports. Most backends expose exactly one kind; Cpu
 * exposes none. The two enum values intentionally share their numbering for the backends, which
 * is asserted in a test.
 */
constexpr PixelBufferNativeHandleKind pixelBufferNativeHandleKindFor(const PixelBufferStorageType storage) {
  switch (storage) {
    case PixelBufferStorageType::Cpu:
      return PixelBufferNativeHandleKind::None;
    case PixelBufferStorageType::D3D11Texture:
      return PixelBufferNativeHandleKind::D3D11Texture2D;
    case PixelBufferStorageType::MetalTexture:
      return PixelBufferNativeHandleKind::MetalTexture;
    case PixelBufferStorageType::OpenGLTexture:
      return PixelBufferNativeHandleKind::OpenGLTexture;
    case PixelBufferStorageType::VulkanImage:
      return PixelBufferNativeHandleKind::VulkanImage;
    case PixelBufferStorageType::AndroidHardwareBuffer:
      return PixelBufferNativeHandleKind::AndroidHardwareBuffer;
    case PixelBufferStorageType::IOSurface:
      return PixelBufferNativeHandleKind::IOSurface;
    case PixelBufferStorageType::OHNativeBuffer:
      return PixelBufferNativeHandleKind::OHNativeBuffer;
    case PixelBufferStorageType::LinuxDmaBuf:
      return PixelBufferNativeHandleKind::LinuxDmaBuf;
    case PixelBufferStorageType::NativeSurface:
      return PixelBufferNativeHandleKind::NativeSurface;
  }
  return PixelBufferNativeHandleKind::None;
}

} // namespace coral

#endif // CORAL_CORE_PIXEL_BUFFER_TYPES_H

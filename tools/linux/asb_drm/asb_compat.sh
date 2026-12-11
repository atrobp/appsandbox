#!/bin/sh
# Print compiler flags for kernel API differences, read from the kernel's
# own headers (argument: the kernel source/headers tree). Kernels up to 6.14
# (e.g. Linux Mint 22, Ubuntu 24.04 HWE) have an .fb_create without the
# drm_format_info argument and a .mode_valid that takes a non-const mode.
inc="$1/include/drm"
f="$inc/drm_gem_framebuffer_helper.h"
if [ -f "$f" ] && ! grep -q 'drm_format_info' "$f"; then
    printf ' -DASB_FB_CREATE_NO_INFO'
fi
f="$inc/drm_modeset_helper_vtables.h"
if [ -f "$f" ] && grep -A1 'mode_valid)(struct drm_connector \*connector,' "$f" |
        grep 'struct drm_display_mode \*mode' | grep -qv const; then
    printf ' -DASB_MODE_VALID_NONCONST'
fi

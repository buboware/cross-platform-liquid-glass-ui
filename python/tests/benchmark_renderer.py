"""Deterministic native OpenGL benchmark, with GPU completion in the timed scope.

Run under a working Qt/OpenGL display, not QT_QPA_PLATFORM=offscreen. This does
not measure desktop compositor, text painting, input latency, or target-device
FPS. --package permits comparison against an unpacked previous release.
"""
from __future__ import annotations

import argparse
from dataclasses import replace
import hashlib
import json
from pathlib import Path
import statistics
import sys
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--samples", type=int, default=16)
    parser.add_argument("--label", default="current")
    parser.add_argument("--verify-damage", action="store_true")
    args = parser.parse_args()
    if args.package:
        sys.path.insert(0, str(args.package.resolve()))
    from PyQt6.QtCore import QRectF
    from PyQt6.QtGui import QOffscreenSurface, QOpenGLContext
    from PyQt6.QtWidgets import QApplication
    from prismglass_native.renderer import GLRenderer, ensure_surface_format, make_background
    from prismglass_native.model import Surface, DrawSurface, MATERIAL_DEFAULTS
    from OpenGL import GL
    import numpy as np
    from PIL import Image

    ensure_surface_format()
    app = QApplication([])
    context = QOpenGLContext()
    assert context.create(), "A native OpenGL context is required"
    surface = QOffscreenSurface()
    surface.setFormat(context.format())
    surface.create()
    assert context.makeCurrent(surface)
    width, height = 720, 480
    benchmark_size = (width, height)
    target = GL.glGenFramebuffers(1)
    target_image = GL.glGenTextures(1)
    GL.glBindTexture(GL.GL_TEXTURE_2D, target_image)
    GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA8, width, height, 0,
                   GL.GL_RGBA, GL.GL_UNSIGNED_BYTE, None)
    GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, target)
    GL.glFramebufferTexture2D(GL.GL_FRAMEBUFFER, GL.GL_COLOR_ATTACHMENT0,
                            GL.GL_TEXTURE_2D, target_image, 0)
    assert GL.glCheckFramebufferStatus(GL.GL_FRAMEBUFFER) == GL.GL_FRAMEBUFFER_COMPLETE
    renderer = GLRenderer()
    source_files = {"renderer.py": Path(sys.modules[GLRenderer.__module__].__file__),
                    "prism.frag": renderer.root / "shaders/prism.frag",
                    "profiles.json": renderer.root / "profiles.json",
                    "uniform_layout.json": renderer.root / "uniform_layout.json"}
    source_hashes = {name: hashlib.sha256(path.read_bytes()).hexdigest()
                     for name, path in source_files.items()}
    background, soft = make_background("grid", width, height)
    clip = QRectF(0, 0, width, height)
    panel_rect = QRectF(24, 20, 672, 440)
    items = [DrawSurface(Surface(QRectF(panel_rect), radius=28, profile="panel",
                                 material="soft"), panel_rect, clip, (1, 0))]
    for row in range(6):
        for column in range(3):
            rect = QRectF(44 + column * 216, 40 + row * 68, 200, 48)
            items.append(DrawSurface(Surface(QRectF(rect), radius=18,
                                           profile="button-text"), rect, clip,
                                     (100 + row * 3 + column, 0), (1, 0)))
    options = dict(MATERIAL_DEFAULTS)
    revision = 1
    render_ratio = 1.0

    def draw(current=items, animated=frozenset()):
        renderer.render(current, width, height, render_ratio, target, (width, height),
                        background, soft, revision, "grid", options, animated)
        GL.glFinish()  # Benchmark synchronization only; never in runtime paths.

    def pixels():
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, target)
        return np.frombuffer(GL.glReadPixels(0, 0, width, height, GL.GL_RGBA,
                                             GL.GL_UNSIGNED_BYTE), np.uint8).reshape(height, width, 4)[::-1].copy()

    draw()
    args.output.mkdir(parents=True, exist_ok=True)
    Image.fromarray(pixels()).save(args.output / f"{args.label}_scene.png")
    samples = {}
    frame_index = 0

    def case(name, update):
        nonlocal frame_index
        durations, submits, draws, preparation = [], [], [], []
        for step in range(args.samples + 4):
            frame_index += 1
            current, active, prep_ms = update(frame_index)
            start = time.perf_counter()
            draw(current, active)
            elapsed = (time.perf_counter() - start) * 1000.0
            if step >= 4:
                durations.append(elapsed)
                submits.append(renderer.cpu_ms)
                draws.append(renderer.draw_calls)
                preparation.append(prep_ms)
        ordered = sorted(durations)
        samples[name] = {
            "samples": len(durations),
            "median_frame_with_gpu_ms": round(statistics.median(durations), 3),
            "p95_frame_with_gpu_ms": round(ordered[min(len(ordered)-1, int(len(ordered)*.95))], 3),
            "median_cpu_submit_ms": round(statistics.median(submits), 3),
            "median_background_preparation_ms": round(statistics.median(preparation), 3),
            "median_optical_draw_calls": statistics.median(draws),
            "frame_with_gpu_ms": [round(value, 3) for value in durations],
        }
        print(args.label, name, samples[name]["median_frame_with_gpu_ms"], "ms", flush=True)

    case("cached_static", lambda i: (items, set(), 0))

    def press(index):
        current = list(items)
        # Change the first child: the old prefix cache then redraws all 18 buttons.
        value = .15 + .7 * ((index % 11) / 10)
        current[1] = replace(items[1], surface=replace(items[1].surface,
            press=value, phase=index / 60, impulse=.08, touch=(.42, .36)))
        return current, {100}, 0
    case("one_button_press", press)

    def refresh(index):
        nonlocal revision, background, soft
        started = time.perf_counter()
        background, soft = make_background("grid", width, height)
        prep = (time.perf_counter() - started) * 1000
        revision += 1
        return items, set(), prep
    case("background_refresh", refresh)

    checks = []
    if args.verify_damage:
        # Partial repaint must equal a full repaint with the same uniforms.
        draw(items)
        scenarios = []
        current, _, _ = press(27)
        scenarios.append(("press_first_nested_button", current))
        scenarios.append(("release_nested_button", list(items)))
        scenarios.append(("press_again_without_carrier_feedback", current))
        moved = list(current)
        moved[2] = replace(moved[2], rect=moved[2].rect.translated(-13, 5))
        scenarios.append(("move_overlapping_child", moved))
        panel_change = list(moved)
        panel_change[0] = replace(panel_change[0], surface=replace(panel_change[0].surface, press=.24))
        scenarios.append(("changed_parent_affects_descendants", panel_change))
        parent_moved = [replace(item, rect=item.rect.translated(7, -5)) for item in panel_change]
        scenarios.append(("move_parent_and_children", parent_moved))
        hidden = panel_change[:8] + panel_change[9:]
        scenarios.append(("remove_child", hidden))
        # A second carrier overlaps the first panel. Updating an earlier child
        # also invalidates the later carrier's sample and all of its children.
        r2 = QRectF(170, 120, 290, 190)
        r3 = QRectF(196, 168, 230, 58)
        overlap = list(items) + [
            DrawSurface(Surface(QRectF(r2), radius=22, profile="panel", material="soft"),
                        r2, clip, (900, 0)),
            DrawSurface(Surface(QRectF(r3), radius=16, profile="button-text"),
                        r3, clip, (901, 0), (900, 0))]
        scenarios.append(("add_overlapping_panel", overlap))
        overlap_pressed = list(overlap)
        overlap_pressed[7] = replace(overlap_pressed[7], surface=replace(overlap_pressed[7].surface, press=.51))
        scenarios.append(("underlay_invalidates_later_carrier", overlap_pressed))
        reparented = list(overlap_pressed)
        reparented[-2] = replace(reparented[-2], parent_key=(1, 0))
        scenarios.append(("reparent_existing_panel", reparented))
        track_rect = QRectF(260, 340, 180, 8)
        knob_rect = QRectF(310, 330, 28, 28)
        slider = list(items) + [
            DrawSurface(Surface(QRectF(track_rect), radius=4, profile="light", shape="track", fill=.34),
                        track_rect, clip, (950, 0), (1, 0)),
            DrawSurface(Surface(QRectF(knob_rect), radius=14, profile="interior-choice"),
                        knob_rect, clip, (950, 1), (1, 0))]
        scenarios.append(("add_track_and_knob", slider))
        filled = list(slider)
        filled[-2] = replace(filled[-2], surface=replace(filled[-2].surface, fill=.67))
        scenarios.append(("track_change_invalidates_knob", filled))
        for name, current in scenarios:
            draw(current, {100})
            partial = pixels()
            was_damage = bool(getattr(renderer, "last_damage_fraction", 1) < 1)
            renderer.frame_signature = None
            renderer.prefix_signature = None
            draw(current, {100})
            complete = pixels()
            difference = np.abs(partial.astype(np.int16) - complete.astype(np.int16))
            result = {"case": name, "used_partial_repaint": was_damage,
                      "max_channel_error": int(difference.max()),
                      "different_pixels": int(np.any(difference > 0, axis=2).sum())}
            checks.append(result)
            assert result["max_channel_error"] <= 1, result
        revision += 1
        background, soft = make_background("aurora", width, height)
        draw(items)
        partial = pixels()
        renderer.frame_signature = renderer.prefix_signature = None
        draw(items)
        error = int(np.abs(partial.astype(np.int16)-pixels().astype(np.int16)).max())
        assert error <= 1, error
        checks.append({"case": "background_revision", "max_channel_error": error})
        width, height = 736, 496
        GL.glBindTexture(GL.GL_TEXTURE_2D, target_image)
        GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA8, width, height, 0,
                       GL.GL_RGBA, GL.GL_UNSIGNED_BYTE, None)
        background, soft = make_background("grid", width, height)
        revision += 1
        draw(items)
        partial = pixels()
        renderer.frame_signature = renderer.prefix_signature = None
        draw(items)
        error = int(np.abs(partial.astype(np.int16)-pixels().astype(np.int16)).max())
        assert error <= 1, error
        checks.append({"case": "framebuffer_and_background_resize", "max_channel_error": error})
        # Auto quality can cap a Retina scene at a fractional optical scale.
        render_ratio = 1.7
        background, soft = make_background("grid", width, height, render_ratio)
        revision += 1
        draw(items)
        current, _, _ = press(34)
        draw(current, {100})
        partial = pixels()
        used_partial = renderer.last_damage_fraction < 1
        renderer.frame_signature = renderer.prefix_signature = None
        draw(current, {100})
        error = int(np.abs(partial.astype(np.int16)-pixels().astype(np.int16)).max())
        assert error <= 1, error
        checks.append({"case": "fractional_optical_scale_1_7", "used_partial_repaint": used_partial,
                       "max_channel_error": error})

    report = {
        "label": args.label,
        "benchmark": "Native Qt OpenGL context; GLRenderer submission through glFinish",
        "target_device_fps_measured": False,
        "excludes": ["Qt text painting", "window composition", "input latency"],
        "resolution": list(benchmark_size), "visible_surfaces": len(items),
        "driver": renderer.driver, "gl_version": renderer.version,
        "source_sha256": source_hashes,
        "warmup_frames_per_case": 4, "cases": samples,
        "damage_correctness": checks,
        "texture_bytes": renderer.texture_bytes,
        "texture_bytes_scope": {"moment": "after the final timing or correctness case",
                                "logical_size": [width, height], "optical_scale": render_ratio},
    }
    (args.output / f"{args.label}_benchmark.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report), flush=True)
    renderer.destroy()
    GL.glDeleteFramebuffers(1, [target])
    GL.glDeleteTextures([target_image])
    context.doneCurrent()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

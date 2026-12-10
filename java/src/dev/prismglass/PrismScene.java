package dev.prismglass;

import java.lang.foreign.Arena;
import java.lang.foreign.MemoryLayout.PathElement;
import java.lang.foreign.MemorySegment;
import java.lang.foreign.ValueLayout;

public final class PrismScene implements AutoCloseable {
    public record Motion(double display, double press, double phase) {}
    public record ControlState(long id, int kind, float value, int flags, boolean focused, boolean hovered, boolean pressed, String label, String text) {}

    private final Arena arena = Arena.ofConfined();
    private MemorySegment scene;

    private static final long DESC_KIND = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("kind"));
    private static final long DESC_PARENT = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("parent"));
    private static final long DESC_RECT = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("rect"));
    private static final long DESC_LABEL = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("label"));
    private static final long DESC_TEXT = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("text"));
    private static final long DESC_FLAGS = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("flags"));
    private static final long DESC_VALUE = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("value"));
    private static final long DESC_MIN = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("minimum"));
    private static final long DESC_MAX = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("maximum"));
    private static final long DESC_MAT = PrismNative.CONTROL_DESC_LAYOUT.byteOffset(PathElement.groupElement("material"));

    public PrismScene() {
        try {
            this.scene = (MemorySegment) PrismNative.pg_scene_create.invokeExact(MemorySegment.NULL);
            if (this.scene.equals(MemorySegment.NULL)) {
                throw new IllegalStateException("pg_scene_create returned NULL");
            }
        } catch (Throwable t) {
            throw new RuntimeException(t);
        }
    }

    public void resize(float width, float height) {
        try {
            PrismNative.pg_scene_resize.invokeExact(scene, width, height);
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public void setAppearance(boolean dark, boolean paper, int quality) {
        try {
            PrismNative.pg_scene_set_appearance.invokeExact(scene, dark ? 1 : 0, paper ? 1 : 0, quality);
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public void setMaterial(float refraction, float dispersion, float roughness, float depth) {
        try {
            PrismNative.pg_scene_set_material.invokeExact(scene, refraction, dispersion, roughness, depth);
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public void setReducedMotion(boolean enabled) {
        try {
            PrismNative.pg_scene_set_reduced_motion.invokeExact(scene, enabled ? 1 : 0);
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public boolean update(double elapsedSeconds) {
        try {
            return ((int) PrismNative.pg_scene_update.invokeExact(scene, elapsedSeconds)) != 0;
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public boolean dispatchPointer(int eventKind, float x, float y, int button) {
        try (Arena tmp = Arena.ofConfined()) {
            MemorySegment ev = tmp.allocate(PrismNative.EVENT_LAYOUT);
            ev.set(ValueLayout.JAVA_INT, 0, eventKind);
            ev.set(ValueLayout.JAVA_FLOAT, 4, x);
            ev.set(ValueLayout.JAVA_FLOAT, 8, y);
            ev.set(ValueLayout.JAVA_INT, 16, button);
            return ((int) PrismNative.pg_scene_event.invokeExact(scene, ev)) != 0;
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public long createControl(int kind, long parent, float x, float y, float w, float h,
                              String label, String text, int flags, float value, float min, float max, int material) {
        try (Arena tmp = Arena.ofConfined()) {
            MemorySegment d = tmp.allocate(PrismNative.CONTROL_DESC_LAYOUT);
            d.fill((byte) 0);
            d.set(ValueLayout.JAVA_INT, DESC_KIND, kind);
            d.set(ValueLayout.JAVA_LONG, DESC_PARENT, parent);
            d.set(ValueLayout.JAVA_FLOAT, DESC_RECT, x);
            d.set(ValueLayout.JAVA_FLOAT, DESC_RECT + 4, y);
            d.set(ValueLayout.JAVA_FLOAT, DESC_RECT + 8, w);
            d.set(ValueLayout.JAVA_FLOAT, DESC_RECT + 12, h);
            if (label != null) d.set(ValueLayout.ADDRESS, DESC_LABEL, tmp.allocateFrom(label));
            if (text != null) d.set(ValueLayout.ADDRESS, DESC_TEXT, tmp.allocateFrom(text));
            d.set(ValueLayout.JAVA_INT, DESC_FLAGS, flags);
            d.set(ValueLayout.JAVA_FLOAT, DESC_VALUE, value);
            d.set(ValueLayout.JAVA_FLOAT, DESC_MIN, min);
            d.set(ValueLayout.JAVA_FLOAT, DESC_MAX, max);
            d.set(ValueLayout.JAVA_INT, DESC_MAT, material);
            return (long) PrismNative.pg_control_create.invokeExact(scene, d);
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public long createPanel(float x, float y, float w, float h, String title, boolean veil) {
        return createControl(PrismNative.KIND_PANEL, 0L, x, y, w, h, title, null, veil ? PrismNative.FLAG_VEIL : 0, 0f, 0f, 0f, PrismNative.MATERIAL_CLEAR);
    }

    public long createButton(long parent, float x, float y, float w, float h, String label) {
        return createControl(PrismNative.KIND_BUTTON, parent, x, y, w, h, label, null, 0, 0f, 0f, 0f, PrismNative.MATERIAL_CLEAR);
    }

    public long createToggle(long parent, float x, float y, float w, float h, String label, boolean on) {
        return createControl(PrismNative.KIND_TOGGLE, parent, x, y, w, h, label, null, on ? PrismNative.FLAG_CHECKED : 0, on ? 1f : 0f, 0f, 1f, PrismNative.MATERIAL_CLEAR);
    }

    public long createSlider(long parent, float x, float y, float w, float h, String label, float value, float min, float max) {
        return createControl(PrismNative.KIND_SLIDER, parent, x, y, w, h, label, null, 0, value, min, max, PrismNative.MATERIAL_CLEAR);
    }

    /** Creates a segmented selector. Separate labels with a vertical bar. */
    public long createSegmented(long parent, float x, float y, float w, float h, String labels, int selected) {
        return createControl(PrismNative.KIND_SEGMENTED, parent, x, y, w, h, labels, null, 0,
                             selected, 0f, 0f, PrismNative.MATERIAL_CLEAR);
    }

    public long createField(long parent, float x, float y, float w, float h, String placeholder, String text) {
        return createControl(PrismNative.KIND_FIELD, parent, x, y, w, h, placeholder, text, 0, 0f, 0f, 0f, PrismNative.MATERIAL_CLEAR);
    }

    public boolean setValue(long id, float value) {
        try {
            return ((int) PrismNative.pg_control_set_value.invokeExact(scene, id, value)) != 0;
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public boolean setText(long id, String text) {
        try (Arena tmp = Arena.ofConfined()) {
            MemorySegment s = text == null ? MemorySegment.NULL : tmp.allocateFrom(text);
            return ((int) PrismNative.pg_control_set_text.invokeExact(scene, id, s)) != 0;
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public Motion getMotion(long id) {
        try (Arena tmp = Arena.ofConfined()) {
            MemorySegment d = tmp.allocate(ValueLayout.JAVA_DOUBLE);
            MemorySegment p = tmp.allocate(ValueLayout.JAVA_DOUBLE);
            MemorySegment ph = tmp.allocate(ValueLayout.JAVA_DOUBLE);
            int ignored = (int) PrismNative.pg_control_get_motion.invokeExact(scene, id, d, p, ph);
            return new Motion(d.get(ValueLayout.JAVA_DOUBLE, 0), p.get(ValueLayout.JAVA_DOUBLE, 0), ph.get(ValueLayout.JAVA_DOUBLE, 0));
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    public ControlState getControl(long id) {
        try (Arena tmp = Arena.ofConfined()) {
            MemorySegment c = tmp.allocate(PrismNative.CONTENT_LAYOUT);
            int ok = (int) PrismNative.pg_control_get.invokeExact(scene, id, c);
            if (ok == 0) return null;
            MemorySegment lptr = c.get(ValueLayout.ADDRESS, PrismNative.CONTENT_LAYOUT.byteOffset(PathElement.groupElement("label")));
            MemorySegment tptr = c.get(ValueLayout.ADDRESS, PrismNative.CONTENT_LAYOUT.byteOffset(PathElement.groupElement("text")));
            String lbl = lptr.equals(MemorySegment.NULL) ? "" : lptr.reinterpret(4096).getString(0);
            String txt = tptr.equals(MemorySegment.NULL) ? "" : tptr.reinterpret(4096).getString(0);
            return new ControlState(
                c.get(ValueLayout.JAVA_LONG, 0),
                c.get(ValueLayout.JAVA_INT, 8),
                c.get(ValueLayout.JAVA_FLOAT, PrismNative.CONTENT_LAYOUT.byteOffset(PathElement.groupElement("value"))),
                c.get(ValueLayout.JAVA_INT, PrismNative.CONTENT_LAYOUT.byteOffset(PathElement.groupElement("flags"))),
                c.get(ValueLayout.JAVA_INT, PrismNative.CONTENT_LAYOUT.byteOffset(PathElement.groupElement("focused"))) != 0,
                c.get(ValueLayout.JAVA_INT, PrismNative.CONTENT_LAYOUT.byteOffset(PathElement.groupElement("hovered"))) != 0,
                c.get(ValueLayout.JAVA_INT, PrismNative.CONTENT_LAYOUT.byteOffset(PathElement.groupElement("pressed"))) != 0,
                lbl,
                txt
            );
        } catch (Throwable t) { throw new RuntimeException(t); }
    }

    @Override
    public void close() {
        if (scene != null && !scene.equals(MemorySegment.NULL)) {
            try { PrismNative.pg_scene_destroy.invokeExact(scene); } catch (Throwable ignored) {}
            scene = MemorySegment.NULL;
        }
        arena.close();
    }
}

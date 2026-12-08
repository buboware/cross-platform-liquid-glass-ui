package dev.prismglass;

import java.lang.foreign.*;
import java.lang.invoke.MethodHandle;
import java.nio.file.Files;
import java.nio.file.Path;

public final class PrismNative {
    public static final int KIND_PANEL = 0;
    public static final int KIND_BUTTON = 1;
    public static final int KIND_TOGGLE = 2;
    public static final int KIND_CHECKBOX = 3;
    public static final int KIND_RADIO = 4;
    public static final int KIND_SLIDER = 5;
    public static final int KIND_SEGMENTED = 6;
    public static final int KIND_FIELD = 7;
    public static final int KIND_PROGRESS = 8;
    public static final int KIND_SPINNER = 9;

    public static final int MATERIAL_CLEAR = 0;
    public static final int MATERIAL_SOFT = 1;
    public static final int MATERIAL_TINTED = 2;

    public static final int QUALITY_BALANCED = 0;
    public static final int QUALITY_HIGH = 1;
    public static final int QUALITY_ECO = 2;

    public static final int FLAG_HIDDEN = 1;
    public static final int FLAG_DISABLED = 2;
    public static final int FLAG_CHECKED = 4;
    public static final int FLAG_READ_ONLY = 8;
    public static final int FLAG_VEIL = 16;
    public static final int FLAG_INDETERMINATE = 32;
    public static final int FLAG_PASSWORD = 64;
    public static final int FLAG_PAUSED = 128;

    public static final int EVENT_POINTER_DOWN = 0;
    public static final int EVENT_POINTER_MOVE = 1;
    public static final int EVENT_POINTER_UP = 2;
    public static final int EVENT_POINTER_CANCEL = 3;
    public static final int EVENT_KEY_DOWN = 4;
    public static final int EVENT_KEY_UP = 5;
    public static final int EVENT_TEXT_COMMIT = 6;
    public static final int EVENT_FOCUS_LOST = 7;

    public static final StructLayout RECT_LAYOUT = MemoryLayout.structLayout(
        ValueLayout.JAVA_FLOAT.withName("x"),
        ValueLayout.JAVA_FLOAT.withName("y"),
        ValueLayout.JAVA_FLOAT.withName("w"),
        ValueLayout.JAVA_FLOAT.withName("h")
    );

    public static final StructLayout CONTROL_DESC_LAYOUT = MemoryLayout.structLayout(
        ValueLayout.JAVA_INT.withName("kind"),
        MemoryLayout.paddingLayout(4),
        ValueLayout.JAVA_LONG.withName("parent"),
        RECT_LAYOUT.withName("rect"),
        ValueLayout.ADDRESS.withName("label"),
        ValueLayout.ADDRESS.withName("text"),
        ValueLayout.ADDRESS.withName("profile"),
        ValueLayout.JAVA_INT.withName("flags"),
        ValueLayout.JAVA_INT.withName("group"),
        ValueLayout.JAVA_FLOAT.withName("value"),
        ValueLayout.JAVA_FLOAT.withName("minimum"),
        ValueLayout.JAVA_FLOAT.withName("maximum"),
        ValueLayout.JAVA_FLOAT.withName("step"),
        ValueLayout.JAVA_FLOAT.withName("radius"),
        ValueLayout.JAVA_INT.withName("material"),
        ValueLayout.JAVA_INT.withName("segment_count"),
        ValueLayout.JAVA_FLOAT.withName("volume")
    );

    public static final StructLayout CONTENT_LAYOUT = MemoryLayout.structLayout(
        ValueLayout.JAVA_LONG.withName("id"),
        ValueLayout.JAVA_INT.withName("kind"),
        RECT_LAYOUT.withName("rect"),
        RECT_LAYOUT.withName("clip"),
        MemoryLayout.paddingLayout(4),
        ValueLayout.ADDRESS.withName("label"),
        ValueLayout.ADDRESS.withName("text"),
        ValueLayout.JAVA_INT.withName("flags"),
        ValueLayout.JAVA_FLOAT.withName("value"),
        ValueLayout.JAVA_FLOAT.withName("minimum"),
        ValueLayout.JAVA_FLOAT.withName("maximum"),
        ValueLayout.JAVA_LONG.withName("caret"),
        ValueLayout.JAVA_LONG.withName("anchor"),
        ValueLayout.JAVA_INT.withName("segment_count"),
        ValueLayout.JAVA_INT.withName("focused"),
        ValueLayout.JAVA_INT.withName("hovered"),
        ValueLayout.JAVA_INT.withName("pressed"),
        ValueLayout.JAVA_INT.withName("dark"),
        MemoryLayout.paddingLayout(4)
    );

    public static final StructLayout EVENT_LAYOUT = MemoryLayout.structLayout(
        ValueLayout.JAVA_INT.withName("kind"),
        ValueLayout.JAVA_FLOAT.withName("x"),
        ValueLayout.JAVA_FLOAT.withName("y"),
        ValueLayout.JAVA_INT.withName("key"),
        ValueLayout.JAVA_INT.withName("button"),
        ValueLayout.JAVA_INT.withName("modifiers"),
        ValueLayout.ADDRESS.withName("text")
    );

    private static final SymbolLookup LIB = loadLibrary();
    private static final Linker LINKER = Linker.nativeLinker();

    public static final MethodHandle pg_scene_create = downcall("pg_scene_create",
        FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
    public static final MethodHandle pg_scene_destroy = downcall("pg_scene_destroy",
        FunctionDescriptor.ofVoid(ValueLayout.ADDRESS));
    public static final MethodHandle pg_scene_resize = downcall("pg_scene_resize",
        FunctionDescriptor.ofVoid(ValueLayout.ADDRESS, ValueLayout.JAVA_FLOAT, ValueLayout.JAVA_FLOAT));
    public static final MethodHandle pg_scene_set_appearance = downcall("pg_scene_set_appearance",
        FunctionDescriptor.ofVoid(ValueLayout.ADDRESS, ValueLayout.JAVA_INT, ValueLayout.JAVA_INT, ValueLayout.JAVA_INT));
    public static final MethodHandle pg_scene_set_material = downcall("pg_scene_set_material",
        FunctionDescriptor.ofVoid(ValueLayout.ADDRESS, ValueLayout.JAVA_FLOAT, ValueLayout.JAVA_FLOAT, ValueLayout.JAVA_FLOAT, ValueLayout.JAVA_FLOAT));
    public static final MethodHandle pg_scene_set_reduced_motion = downcall("pg_scene_set_reduced_motion",
        FunctionDescriptor.ofVoid(ValueLayout.ADDRESS, ValueLayout.JAVA_INT));
    public static final MethodHandle pg_scene_update = downcall("pg_scene_update",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_DOUBLE));
    public static final MethodHandle pg_scene_needs_frame = downcall("pg_scene_needs_frame",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS));
    public static final MethodHandle pg_scene_event = downcall("pg_scene_event",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.ADDRESS));
    public static final MethodHandle pg_scene_focus = downcall("pg_scene_focus",
        FunctionDescriptor.of(ValueLayout.JAVA_LONG, ValueLayout.ADDRESS));
    public static final MethodHandle pg_control_create = downcall("pg_control_create",
        FunctionDescriptor.of(ValueLayout.JAVA_LONG, ValueLayout.ADDRESS, ValueLayout.ADDRESS));
    public static final MethodHandle pg_control_remove = downcall("pg_control_remove",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_LONG));
    public static final MethodHandle pg_control_get = downcall("pg_control_get",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_LONG, ValueLayout.ADDRESS));
    public static final MethodHandle pg_control_get_motion = downcall("pg_control_get_motion",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_LONG, ValueLayout.ADDRESS, ValueLayout.ADDRESS, ValueLayout.ADDRESS));
    public static final MethodHandle pg_control_set_value = downcall("pg_control_set_value",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_LONG, ValueLayout.JAVA_FLOAT));
    public static final MethodHandle pg_control_set_text = downcall("pg_control_set_text",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_LONG, ValueLayout.ADDRESS));
    public static final MethodHandle pg_control_set_label = downcall("pg_control_set_label",
        FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_LONG, ValueLayout.ADDRESS));

    private static SymbolLookup loadLibrary() {
        String prop = System.getProperty("prismglass.lib");
        if (prop != null && !prop.isEmpty()) {
            return SymbolLookup.libraryLookup(Path.of(prop), Arena.global());
        }
        String os = System.getProperty("os.name", "").toLowerCase();
        String libName = os.contains("mac") ? "libprismglass.dylib"
            : os.contains("win") ? "prismglass.dll" : "libprismglass.so";
        Path[] candidates = new Path[] {
            Path.of("../c/build", libName),
            Path.of("c/build", libName),
            Path.of(libName)
        };
        for (Path p : candidates) {
            if (Files.exists(p)) {
                return SymbolLookup.libraryLookup(p.toAbsolutePath(), Arena.global());
            }
        }
        return SymbolLookup.libraryLookup("prismglass", Arena.global());
    }

    private static MethodHandle downcall(String name, FunctionDescriptor desc) {
        MemorySegment sym = LIB.find(name).orElseThrow(() -> new UnsatisfiedLinkError("Missing symbol: " + name));
        return LINKER.downcallHandle(sym, desc);
    }

    private PrismNative() {}
}

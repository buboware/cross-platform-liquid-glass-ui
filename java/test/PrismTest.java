import dev.prismglass.PrismNative;
import dev.prismglass.PrismScene;

public class PrismTest {
    public static void main(String[] args) {
        try (PrismScene scene = new PrismScene()) {
            scene.resize(800, 600);
            scene.setAppearance(true, false, PrismNative.QUALITY_BALANCED);

            long panel = scene.createPanel(20, 20, 420, 320, "Settings", false);
            long btn = scene.createButton(panel, 24, 24, 140, 40, "Apply");
            long toggle = scene.createToggle(panel, 24, 80, 120, 34, "Sync", false);
            long slider = scene.createSlider(panel, 24, 130, 260, 36, "Opacity", 40f, 0f, 100f);
            long field = scene.createField(panel, 24, 180, 260, 40, "Name", "Prism");

            assert panel != 0 && btn != 0 && toggle != 0 && slider != 0 && field != 0;

            scene.dispatchPointer(PrismNative.EVENT_POINTER_DOWN, 114, 64, 1);
            scene.update(1.0 / 60.0);
            PrismScene.Motion m = scene.getMotion(btn);
            assert m.press() > 0.0 : "Expected press > 0";

            scene.dispatchPointer(PrismNative.EVENT_POINTER_UP, 114, 64, 1);
            for (int i = 0; i < 60; i++) scene.update(1.0 / 60.0);

            scene.dispatchPointer(PrismNative.EVENT_POINTER_DOWN, 60, 117, 1);
            scene.dispatchPointer(PrismNative.EVENT_POINTER_UP, 60, 117, 1);
            PrismScene.ControlState sw = scene.getControl(toggle);
            assert sw != null && sw.value() > 0.5f : "Expected toggle checked";

            assert scene.setValue(slider, 75f);
            assert Math.abs(scene.getControl(slider).value() - 75f) < 1e-4f;

            assert scene.setText(field, "Java FFM");
            assert "Java FFM".equals(scene.getControl(field).text());

            System.out.println("{\"suite\":\"java_ffm\",\"status\":\"passed\",\"controls\":5}");
        }
    }
}

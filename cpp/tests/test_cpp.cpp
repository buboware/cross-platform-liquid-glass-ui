#include "prismglass.hpp"
#include <cassert>
#include <cmath>
#include <iostream>
#include <vector>

int main() {
    pg::Scene scene;
    scene.resize(800, 600);
    scene.set_appearance(true);

    std::vector<pg_action> actions;
    scene.on_action_cb([&](pg_id, pg_action act) {
        actions.push_back(act);
    });

    auto panel = scene.panel({20, 20, 420, 320}, "Settings");
    auto btn = scene.button({24, 24, 140, 40}, "Apply", panel.id());
    auto sw = scene.toggle({24, 80, 120, 34}, "Sync", false, panel.id());
    auto sld = scene.slider({24, 130, 260, 36}, "Opacity", 50.0f, 0.0f, 100.0f, panel.id());
    auto fld = scene.field({24, 180, 260, 40}, "Name", "Prism", panel.id());

    assert(panel && btn && sw && sld && fld);

    // Click the button (20+24=44, 20+24=44 -> center at 114, 64)
    scene.pointer_down(114, 64);
    scene.update(1.0 / 60.0);
    auto m = btn.motion();
    assert(m.press > 0.0);

    scene.pointer_up(114, 64);
    for (int i = 0; i < 60; i++) scene.update(1.0 / 60.0);

    // Toggle switch
    scene.pointer_down(60, 117);
    scene.pointer_up(60, 117);
    pg_content sw_state{};
    assert(sw.get(sw_state) && sw_state.value > 0.5f);

    // Slider & field updates
    assert(sld.set_value(82.5f));
    pg_content sld_state{};
    assert(sld.get(sld_state) && std::fabs(sld_state.value - 82.5f) < 1e-4f);

    assert(fld.set_text("Updated"));
    pg_content fld_state{};
    assert(fld.get(fld_state) && std::string(fld_state.text) == "Updated");

    assert(!actions.empty());
    std::cout << "{\"suite\":\"cpp_wrapper\",\"status\":\"passed\",\"actions\":" << actions.size() << "}\n";
    return 0;
}

#ifndef PRISMGLASS_HPP
#define PRISMGLASS_HPP

#include "prismglass.h"
#include <functional>
#include <stdexcept>
#include <string>
#include <utility>

namespace pg {

struct MotionState {
    double display = 0.0;
    double press = 0.0;
    double phase = 0.0;
};

class Scene;

class Control {
public:
    Control() = default;
    Control(pg_scene *scene, pg_id id) : scene_(scene), id_(id) {}

    pg_id id() const { return id_; }
    explicit operator bool() const { return scene_ != nullptr && id_ != 0; }

    bool set_rect(float x, float y, float w, float h) {
        return pg_control_set_rect(scene_, id_, pg_rect{x, y, w, h}) != 0;
    }
    bool set_value(float v) { return pg_control_set_value(scene_, id_, v) != 0; }
    bool set_volume(float v) { return pg_control_set_volume(scene_, id_, v) != 0; }
    bool set_flags(uint32_t f) { return pg_control_set_flags(scene_, id_, f) != 0; }
    bool set_label(const std::string &s) { return pg_control_set_label(scene_, id_, s.c_str()) != 0; }
    bool set_text(const std::string &s) { return pg_control_set_text(scene_, id_, s.c_str()) != 0; }
    bool select(size_t anchor, size_t caret) { return pg_control_select(scene_, id_, anchor, caret) != 0; }
    bool replace_selection(const std::string &s) { return pg_control_replace_selection(scene_, id_, s.c_str()) != 0; }
    bool remove() { return pg_control_remove(scene_, id_) != 0; }

    bool get(pg_content &out) const { return pg_control_get(scene_, id_, &out) != 0; }
    MotionState motion() const {
        MotionState m;
        pg_control_get_motion(scene_, id_, &m.display, &m.press, &m.phase);
        return m;
    }

private:
    pg_scene *scene_ = nullptr;
    pg_id id_ = 0;
};

class Scene {
public:
    using InvalidateFn = std::function<void(pg_rect)>;
    using ActionFn = std::function<void(pg_id, pg_action)>;
    using FocusFn = std::function<void(pg_id, pg_rect, bool)>;

    Scene() {
        host_.abi_version = PG_ABI_VERSION;
        host_.user = this;
        host_.invalidate = &Scene::on_invalidate;
        host_.action = &Scene::on_action;
        host_.focus = &Scene::on_focus;
        scene_ = pg_scene_create(&host_);
        if (!scene_) throw std::runtime_error("pg_scene_create failed");
    }

    ~Scene() {
        if (scene_) pg_scene_destroy(scene_);
    }

    Scene(const Scene &) = delete;
    Scene &operator=(const Scene &) = delete;

    pg_scene *raw() const { return scene_; }

    void on_invalidate_cb(InvalidateFn fn) { invalidate_cb_ = std::move(fn); }
    void on_action_cb(ActionFn fn) { action_cb_ = std::move(fn); }
    void on_focus_cb(FocusFn fn) { focus_cb_ = std::move(fn); }

    void resize(float w, float h) { pg_scene_resize(scene_, w, h); }
    void set_appearance(bool dark, bool paper = false, pg_quality q = PG_BALANCED) {
        pg_scene_set_appearance(scene_, dark ? 1 : 0, paper ? 1 : 0, q);
    }
    void set_material(float refraction, float dispersion, float roughness, float depth) {
        pg_scene_set_material(scene_, refraction, dispersion, roughness, depth);
    }
    void set_reduced_motion(bool enabled) { pg_scene_set_reduced_motion(scene_, enabled ? 1 : 0); }

    bool update(double dt) { return pg_scene_update(scene_, dt) != 0; }
    bool needs_frame() const { return pg_scene_needs_frame(scene_) != 0; }
    bool dispatch(const pg_event &ev) { return pg_scene_event(scene_, &ev) != 0; }
    bool pointer_down(float x, float y, int btn = 1) {
        pg_event ev{PG_POINTER_DOWN, x, y, 0, btn, 0, nullptr};
        return dispatch(ev);
    }
    bool pointer_move(float x, float y) {
        pg_event ev{PG_POINTER_MOVE, x, y, 0, 0, 0, nullptr};
        return dispatch(ev);
    }
    bool pointer_up(float x, float y, int btn = 1) {
        pg_event ev{PG_POINTER_UP, x, y, 0, btn, 0, nullptr};
        return dispatch(ev);
    }

    pg_id focus() const { return pg_scene_focus(scene_); }
    bool set_focus(pg_id id) { return pg_scene_set_focus(scene_, id) != 0; }

    Control create(const pg_control_desc &desc) {
        return Control(scene_, pg_control_create(scene_, &desc));
    }

    Control panel(pg_rect r, const std::string &title = "", bool veil = false, pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_PANEL; d.parent = parent; d.rect = r;
        d.label = title.empty() ? nullptr : title.c_str();
        d.flags = veil ? PG_VEIL : 0;
        return create(d);
    }

    Control button(pg_rect r, const std::string &label, pg_id parent = 0, pg_material mat = PG_CLEAR) {
        pg_control_desc d{};
        d.kind = PG_BUTTON; d.parent = parent; d.rect = r;
        d.label = label.c_str(); d.material = mat;
        return create(d);
    }

    Control toggle(pg_rect r, const std::string &label, bool checked = false, pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_TOGGLE; d.parent = parent; d.rect = r;
        d.label = label.c_str(); d.maximum = 1.0f;
        d.value = checked ? 1.0f : 0.0f;
        d.flags = checked ? PG_CHECKED : 0;
        return create(d);
    }

    Control checkbox(pg_rect r, const std::string &label, bool checked = false, pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_CHECKBOX; d.parent = parent; d.rect = r;
        d.label = label.c_str(); d.maximum = 1.0f;
        d.value = checked ? 1.0f : 0.0f;
        d.flags = checked ? PG_CHECKED : 0;
        return create(d);
    }

    Control slider(pg_rect r, const std::string &label, float val, float lo = 0.f, float hi = 100.f, pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_SLIDER; d.parent = parent; d.rect = r;
        d.label = label.c_str(); d.value = val; d.minimum = lo; d.maximum = hi;
        return create(d);
    }

    Control field(pg_rect r, const std::string &placeholder, const std::string &text = "", pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_FIELD; d.parent = parent; d.rect = r;
        d.label = placeholder.c_str();
        d.text = text.empty() ? nullptr : text.c_str();
        return create(d);
    }

    Control segmented(pg_rect r, const std::string &labels_pipe, int active = 0, pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_SEGMENTED; d.parent = parent; d.rect = r;
        d.label = labels_pipe.c_str(); d.value = static_cast<float>(active);
        return create(d);
    }

    Control progress(pg_rect r, float val = 0.0f, pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_PROGRESS; d.parent = parent; d.rect = r;
        d.value = val; d.minimum = 0.0f; d.maximum = 1.0f;
        return create(d);
    }

    Control spinner(pg_rect r, pg_id parent = 0) {
        pg_control_desc d{};
        d.kind = PG_SPINNER; d.parent = parent; d.rect = r;
        return create(d);
    }

private:
    static void on_invalidate(void *u, pg_rect dmg) {
        auto *s = static_cast<Scene *>(u);
        if (s && s->invalidate_cb_) s->invalidate_cb_(dmg);
    }
    static void on_action(void *u, pg_id id, pg_action act) {
        auto *s = static_cast<Scene *>(u);
        if (s && s->action_cb_) s->action_cb_(id, act);
    }
    static void on_focus(void *u, pg_id id, pg_rect caret, int editable) {
        auto *s = static_cast<Scene *>(u);
        if (s && s->focus_cb_) s->focus_cb_(id, caret, editable != 0);
    }

    pg_host host_{};
    pg_scene *scene_ = nullptr;
    InvalidateFn invalidate_cb_;
    ActionFn action_cb_;
    FocusFn focus_cb_;
};

class GlRenderer {
public:
    GlRenderer(pg_gl_loader loader, void *user = nullptr) {
        char err[512] = {0};
        gl_ = pg_gl_create(loader, user, err, sizeof(err));
        if (!gl_) throw std::runtime_error(err[0] ? err : "pg_gl_create failed");
    }
    ~GlRenderer() {
        if (gl_) pg_gl_destroy(gl_);
    }
    GlRenderer(const GlRenderer &) = delete;
    GlRenderer &operator=(const GlRenderer &) = delete;

    pg_gl *raw() const { return gl_; }
    bool upload_background(const void *rgba, int w, int h, uint64_t rev) {
        return pg_gl_upload_background(gl_, rgba, w, h, rev) != 0;
    }
    bool render(const Scene &scene, uint32_t fbo, int fw, int fh, bool overlay_only = false) {
        return pg_gl_render(gl_, scene.raw(), fbo, fw, fh, overlay_only ? 1 : 0) != 0;
    }
    pg_gl_stats stats() const {
        pg_gl_stats out{};
        pg_gl_get_stats(gl_, &out);
        return out;
    }

private:
    pg_gl *gl_ = nullptr;
};

} // namespace pg

#endif

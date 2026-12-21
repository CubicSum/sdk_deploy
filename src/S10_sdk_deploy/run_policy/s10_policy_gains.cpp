/**
 * @file s10_policy_gains.cpp
 * @brief Default PD gains of the S10 RL policy. Edit kp / kd here.
 *
 * This file only depends on the C++ standard library on purpose: changing a
 * gain recompiles this single translation unit and then relinks rl_deploy,
 * instead of recompiling everything that includes the policy runner header.
 *
 * Joint order (matches S10PolicyRunner::robot_order):
 *   fl_hipx, fl_hipy, fl_knee, fl_wheel,
 *   fr_hipx, fr_hipy, fr_knee, fr_wheel,
 *   hl_hipx, hl_hipy, hl_knee, hl_wheel,
 *   hr_hipx, hr_hipy, hr_knee, hr_wheel
 *
 * The defaults below are the ones the SDK has always shipped with:
 *   kp = (80, 80, 80, 0)   per leg
 *   kd = (2, 2, 2, 0.8)    per leg
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "s10_policy_gains.h"

#include <cstddef>

namespace s10_policy_gains {

Gains Default() {
    // ----------------- tune kp / kd here -----------------
    // (在这里修改 kp / kd)
    // One leg is (hipx, hipy, knee, wheel); all four legs share the same values.
    const std::array<float, 4> kp = {80.f, 80.f, 80.f, 0.f};
    const std::array<float, 4> kd = {2.f, 2.f, 2.f, 0.8f};
    // ------------------------------------------------------

    Gains gains;
    constexpr std::size_t joints_per_leg = 4;
    constexpr std::size_t num_legs = static_cast<std::size_t>(kNumJoints) / joints_per_leg;
    for (std::size_t leg = 0; leg < num_legs; ++leg) {
        for (std::size_t joint = 0; joint < joints_per_leg; ++joint) {
            gains.kp[leg * joints_per_leg + joint] = kp[joint];
            gains.kd[leg * joints_per_leg + joint] = kd[joint];
        }
    }
    return gains;
}

}  // namespace s10_policy_gains

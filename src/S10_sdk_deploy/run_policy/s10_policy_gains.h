/**
 * @file s10_policy_gains.h
 * @brief Default PD gains of the S10 RL policy.
 *
 * The values live in s10_policy_gains.cpp, a translation unit with no
 * dependencies besides the C++ standard library, so that tuning kp / kd only
 * recompiles that one file before rl_deploy is relinked. Keep this header free
 * of Eigen, ROS and ONNX Runtime includes for the same reason.
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#pragma once

#include <array>

namespace s10_policy_gains {

/// Number of joints driven by the policy (fl, fr, hl, hr; hipx, hipy, knee, wheel).
constexpr int kNumJoints = 16;

/// PD gains applied to the policy action, one entry per joint.
struct Gains {
    std::array<float, kNumJoints> kp;
    std::array<float, kNumJoints> kd;
};

/// Default gains in S10PolicyRunner joint order (see robot_order there).
Gains Default();

}  // namespace s10_policy_gains

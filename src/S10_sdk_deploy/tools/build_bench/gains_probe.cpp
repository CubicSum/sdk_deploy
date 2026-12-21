/**
 * @file gains_probe.cpp
 * @brief Runs the S10 policy the way RLControlState does and prints the PD
 *        gains it applies, to prove that the kp / kd compiled into a build are
 *        the ones used by the policy inference.
 *
 * kp / kd are ramped in over the first 150 policy steps; the probe runs 200
 * steps so that the printed values are the configured gains themselves.
 */

#include "s10_policy_runner.hpp"

#include <cstdio>

int main(int argc, char** argv) {
    if (argc < 2) {
        std::fprintf(stderr, "usage: gains_probe <policy.onnx>\n");
        return 2;
    }

    S10PolicyRunner runner("s10_policy", argv[1]);
    runner.OnEnter();

    RobotBasicState state;
    UserCommand command{};
    RobotAction action;
    for (int step = 0; step < 200; ++step) {
        action = runner.getRobotAction(state, command);
    }

    std::printf("KP");
    for (int i = 0; i < action.kp.size(); ++i) std::printf(" %.4f", action.kp(i));
    std::printf("\nKD");
    for (int i = 0; i < action.kd.size(); ++i) std::printf(" %.4f", action.kd(i));
    std::printf("\n");
    return 0;
}

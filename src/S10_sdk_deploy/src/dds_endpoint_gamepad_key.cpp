/**
 * @file dds_endpoint_gamepad_key.cpp
 * @brief subscription to /GAMEPAD_KEY
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

rclcpp::Subscription<std_msgs::msg::String>::SharedPtr MakeGamepadKeySubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, GamepadKeyCallback callback) {
    return node.create_subscription<std_msgs::msg::String>("/GAMEPAD_KEY", qos, std::move(callback));
}

}  // namespace s10_dds

/**
 * @file dds_endpoint_steer.cpp
 * @brief subscription to /STEER
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

rclcpp::Subscription<drdds::msg::Steer>::SharedPtr MakeSteerSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, SteerCallback callback) {
    return node.create_subscription<drdds::msg::Steer>("/STEER", qos, std::move(callback));
}

}  // namespace s10_dds

/**
 * @file dds_endpoint_joints_data.cpp
 * @brief subscription to /JOINTS_DATA
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

rclcpp::Subscription<drdds::msg::JointsData>::SharedPtr MakeJointsDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, JointsDataCallback callback) {
    return node.create_subscription<drdds::msg::JointsData>("/JOINTS_DATA", qos, std::move(callback));
}

}  // namespace s10_dds

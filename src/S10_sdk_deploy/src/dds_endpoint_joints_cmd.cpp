/**
 * @file dds_endpoint_joints_cmd.cpp
 * @brief publisher of /JOINTS_CMD
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

rclcpp::Publisher<drdds::msg::JointsDataCmd>::SharedPtr MakeJointsCmdPublisher(
    rclcpp::Node& node, const rclcpp::QoS& qos) {
    return node.create_publisher<drdds::msg::JointsDataCmd>("/JOINTS_CMD", qos);
}

}  // namespace s10_dds

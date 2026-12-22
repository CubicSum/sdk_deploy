/**
 * @file dds_endpoint_imu_data.cpp
 * @brief subscription to /IMU_DATA
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

rclcpp::Subscription<drdds::msg::ImuData>::SharedPtr MakeImuDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, ImuDataCallback callback) {
    return node.create_subscription<drdds::msg::ImuData>("/IMU_DATA", qos, std::move(callback));
}

}  // namespace s10_dds

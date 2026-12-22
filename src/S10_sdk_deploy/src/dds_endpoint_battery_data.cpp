/**
 * @file dds_endpoint_battery_data.cpp
 * @brief subscription to /BATTERY_DATA
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

rclcpp::Subscription<drdds::msg::BatteryData>::SharedPtr MakeBatteryDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, BatteryDataCallback callback) {
    return node.create_subscription<drdds::msg::BatteryData>("/BATTERY_DATA", qos, std::move(callback));
}

}  // namespace s10_dds

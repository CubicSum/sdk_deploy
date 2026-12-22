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

SubscriptionOf<drdds::msg::BatteryData> MakeBatteryDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, BatteryDataCallback callback) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    return MakeSubscription<drdds::msg::BatteryData>(node, "/BATTERY_DATA", "drdds/msg/BatteryData", qos, std::move(callback));
#else
    return node.create_subscription<drdds::msg::BatteryData>("/BATTERY_DATA", qos, std::move(callback));
#endif
}

}  // namespace s10_dds

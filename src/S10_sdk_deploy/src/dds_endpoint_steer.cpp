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

SubscriptionOf<drdds::msg::Steer> MakeSteerSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, SteerCallback callback) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    return MakeSubscription<drdds::msg::Steer>(node, "/STEER", "drdds/msg/Steer", qos, std::move(callback));
#else
    return node.create_subscription<drdds::msg::Steer>("/STEER", qos, std::move(callback));
#endif
}

}  // namespace s10_dds

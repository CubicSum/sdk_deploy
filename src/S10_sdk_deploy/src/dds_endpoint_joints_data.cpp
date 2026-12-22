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

SubscriptionOf<drdds::msg::JointsData> MakeJointsDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, JointsDataCallback callback) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    return MakeSubscription<drdds::msg::JointsData>(node, "/JOINTS_DATA", "drdds/msg/JointsData", qos, std::move(callback));
#else
    return node.create_subscription<drdds::msg::JointsData>("/JOINTS_DATA", qos, std::move(callback));
#endif
}

}  // namespace s10_dds

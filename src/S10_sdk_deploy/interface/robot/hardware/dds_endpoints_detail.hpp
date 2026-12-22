/**
 * @file dds_endpoints_detail.hpp
 * @brief what only the files with an rclcpp endpoint need
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-23
 *
 * @copyright Copyright (c) 2026 DeepRobotics
 *
 */

#pragma once

#include "hardware/dds_endpoints.hpp"

// The node with create_publisher() and create_subscription(), rclcpp::spin_some(), and with them
// the templates of rclcpp for the topic of the file that includes this.
#include "rclcpp/node.hpp"
#include "rclcpp/executors.hpp"
#ifdef S10_DDS_GENERIC_ENDPOINTS
#include "rclcpp/serialization.hpp"
#endif

namespace s10_dds {

#ifdef S10_DDS_GENERIC_ENDPOINTS

/// Makes the subscription of a topic through the untyped subscription of
/// rclcpp: the message is deserialized into its type and given to the callback.
template <typename Message, typename Callback>
Subscription MakeSubscription(
    rclcpp::Node& node, const char* topic, const char* type,
    const rclcpp::QoS& qos, Callback&& callback) {
    return node.create_generic_subscription(
        topic, type, qos,
        [callback = std::forward<Callback>(callback)](std::unique_ptr<rclcpp::SerializedMessage> message) {
            auto typed = std::make_shared<Message>();
            rclcpp::Serialization<Message>().deserialize_message(message.get(), typed.get());
            callback(typed);
        });
}

#endif

}  // namespace s10_dds

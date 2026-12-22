/**
 * @file dds_endpoints.hpp
 * @brief the rclcpp publishers and subscriptions of the S10 DDS interfaces
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 *
 */

#pragma once

#include <functional>
#include <memory>
#include <utility>

#include "rclcpp/node.hpp"
#include "rclcpp/publisher.hpp"
#include "rclcpp/subscription.hpp"
#include "rclcpp/qos.hpp"
#ifdef S10_DDS_GENERIC_ENDPOINTS
#include "rclcpp/serialization.hpp"
#endif

#include "drdds/msg/battery_data.hpp"
#include "drdds/msg/imu_data.hpp"
#include "drdds/msg/joints_data.hpp"
#include "drdds/msg/joints_data_cmd.hpp"
#include "drdds/msg/steer.hpp"
#include "std_msgs/msg/string.hpp"

// Creating a publisher or a subscription of a message type makes the compiler
// instantiate the rclcpp templates for that type, which takes several seconds
// per topic. Each factory below lives in its own translation unit so that the
// topics are compiled in parallel instead of one after the other.
//
// The factories come in two forms, chosen at build time:
//
// - typed (the original code): rclcpp::Subscription<M> and rclcpp::Publisher<M>
//   for every message type M.
// - shared (-DS10_DDS_GENERIC_ENDPOINTS): rclcpp's subscription and publisher
//   without a message type (the ones `ros2 topic echo` uses, created by topic
//   name and type name). rclcpp is then instantiated once for all topics, not
//   once per message type: the compiler has far less to optimize. The
//   callbacks still get the message of their type: the factory deserializes
//   it. Topic names, type names and QoS are the same. What is not there: a
//   subscription without a type cannot use the intra-process communication of
//   rclcpp, which this SDK does not enable.
namespace s10_dds {

#ifdef S10_DDS_GENERIC_ENDPOINTS
template <typename Message>
using SubscriptionOf = rclcpp::GenericSubscription::SharedPtr;
template <typename Message>
using PublisherOf = rclcpp::GenericPublisher::SharedPtr;
#else
template <typename Message>
using SubscriptionOf = typename rclcpp::Subscription<Message>::SharedPtr;
template <typename Message>
using PublisherOf = typename rclcpp::Publisher<Message>::SharedPtr;
#endif

/// Publishes a message through the publisher of its topic, whatever its form.
template <typename Message, typename Publisher>
void Publish(const Publisher& publisher, const Message& message) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    rclcpp::Serialization<Message> serialization;
    rclcpp::SerializedMessage serialized;
    serialization.serialize_message(&message, &serialized);
    publisher->publish(serialized);
#else
    publisher->publish(message);
#endif
}

using JointsDataCallback = std::function<void(drdds::msg::JointsData::SharedPtr)>;
using ImuDataCallback = std::function<void(drdds::msg::ImuData::SharedPtr)>;
using BatteryDataCallback = std::function<void(drdds::msg::BatteryData::SharedPtr)>;
using SteerCallback = std::function<void(drdds::msg::Steer::SharedPtr)>;
using GamepadKeyCallback = std::function<void(std_msgs::msg::String::SharedPtr)>;

/// Publisher of /JOINTS_CMD (DdsInterface).
PublisherOf<drdds::msg::JointsDataCmd> MakeJointsCmdPublisher(rclcpp::Node& node, const rclcpp::QoS& qos);

/// Subscription to /JOINTS_DATA (DdsInterface).
SubscriptionOf<drdds::msg::JointsData> MakeJointsDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, JointsDataCallback callback);

/// Subscription to /IMU_DATA (DdsInterface).
SubscriptionOf<drdds::msg::ImuData> MakeImuDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, ImuDataCallback callback);

/// Subscription to /BATTERY_DATA (DdsInterface).
SubscriptionOf<drdds::msg::BatteryData> MakeBatteryDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, BatteryDataCallback callback);

/// Subscription to /STEER (DdsCommandInterface).
SubscriptionOf<drdds::msg::Steer> MakeSteerSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, SteerCallback callback);

/// Subscription to /GAMEPAD_KEY (DdsCommandInterface).
SubscriptionOf<std_msgs::msg::String> MakeGamepadKeySubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, GamepadKeyCallback callback);

#ifdef S10_DDS_GENERIC_ENDPOINTS

/// Makes the subscription of a topic through the untyped subscription of
/// rclcpp: the message is deserialized into its type and given to the callback.
template <typename Message, typename Callback>
SubscriptionOf<Message> MakeSubscription(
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

// A round trip through the endpoints of the S10 DDS interface layer, in both
// directions and on a real ROS 2 middleware: a typed publisher of this test
// sends a message of every topic the SDK subscribes to, and the callback the
// SDK's subscription gets must see the values; the publisher of the SDK sends
// a JointsDataCmd, which a typed subscription of this test must see.
//
// Which subscription and publisher the SDK's factories make is decided by the
// build (see interface/robot/hardware/dds_endpoints.hpp); the test is the
// same for both.
#include <atomic>
#include <chrono>
#include <iostream>

#include "hardware/dds_endpoints.hpp"
#include "rclcpp/executors.hpp"

namespace {
std::atomic<int> received{0};
std::atomic<bool> ok{true};

template <typename Message>
void expect(const typename Message::SharedPtr& message, bool value_ok) {
    if (!message || !value_ok) {
        ok = false;
    }
    received++;
}
}  // namespace

int main(int argc, char** argv) {
    rclcpp::init(argc, argv);
    auto node = std::make_shared<rclcpp::Node>("endpoint_roundtrip");
    const rclcpp::QoS qos(10);

    // the subscriptions of the SDK, with their callbacks
    auto joints = s10_dds::MakeJointsDataSubscription(*node, qos, [](drdds::msg::JointsData::SharedPtr m) {
        expect<drdds::msg::JointsData>(m, m && m->data.joints_data[0].position == 81.f && m->data.joints_data[0].velocity == 2.5f);
    });
    auto imu = s10_dds::MakeImuDataSubscription(*node, qos, [](drdds::msg::ImuData::SharedPtr m) {
        expect<drdds::msg::ImuData>(m, m && m->data.roll == 0.25f && m->data.acc_z == 9.81f);
    });
    auto battery = s10_dds::MakeBatteryDataSubscription(*node, qos, [](drdds::msg::BatteryData::SharedPtr m) {
        expect<drdds::msg::BatteryData>(m, m && m->data.size() == 2 && m->data[1].voltage == 481);
    });
    auto steer = s10_dds::MakeSteerSubscription(*node, qos, [](drdds::msg::Steer::SharedPtr m) {
        expect<drdds::msg::Steer>(m, m && m->data.x == 0.5f && m->data.yaw == -1.5f);
    });
    auto key = s10_dds::MakeGamepadKeySubscription(*node, qos, [](std_msgs::msg::String::SharedPtr m) {
        expect<std_msgs::msg::String>(m, m && m->data == "A");
    });
    // the publisher of the SDK, seen through a typed subscription
    auto cmd_seen = node->create_subscription<drdds::msg::JointsDataCmd>(
        "/JOINTS_CMD", qos, [](drdds::msg::JointsDataCmd::SharedPtr m) {
            expect<drdds::msg::JointsDataCmd>(m, m && m->data.joints_data[0].kp == 82.f && m->data.joints_data[0].kd == 2.2f);
        });
    auto cmd = s10_dds::MakeJointsCmdPublisher(*node, qos);
    (void)cmd_seen;

    // typed publishers of this test for the topics the SDK subscribes to
    auto joints_pub = node->create_publisher<drdds::msg::JointsData>("/JOINTS_DATA", qos);
    auto imu_pub = node->create_publisher<drdds::msg::ImuData>("/IMU_DATA", qos);
    auto battery_pub = node->create_publisher<drdds::msg::BatteryData>("/BATTERY_DATA", qos);
    auto steer_pub = node->create_publisher<drdds::msg::Steer>("/STEER", qos);
    auto key_pub = node->create_publisher<std_msgs::msg::String>("/GAMEPAD_KEY", qos);

    drdds::msg::JointsData joints_data;
    joints_data.data.joints_data[0].position = 81.f;
    joints_data.data.joints_data[0].velocity = 2.5f;
    drdds::msg::ImuData imu_data;
    imu_data.data.roll = 0.25f;
    imu_data.data.acc_z = 9.81f;
    drdds::msg::BatteryData battery_data;
    battery_data.data.resize(2);
    battery_data.data[1].voltage = 481;
    drdds::msg::Steer steer_data;
    steer_data.data.x = 0.5f;
    steer_data.data.yaw = -1.5f;
    std_msgs::msg::String key_data;
    key_data.data = "A";
    drdds::msg::JointsDataCmd cmd_data;
    cmd_data.data.joints_data[0].kp = 82.f;
    cmd_data.data.joints_data[0].kd = 2.2f;

    rclcpp::WallRate rate(std::chrono::milliseconds(50));
    for (int round = 0; round < 100 && received < 6; ++round) {
        // discovery takes a few rounds: publish until everything came through
        if (round >= 2) {
            joints_pub->publish(joints_data);
            imu_pub->publish(imu_data);
            battery_pub->publish(battery_data);
            steer_pub->publish(steer_data);
            key_pub->publish(key_data);
            s10_dds::PublishJointsCmd(cmd, cmd_data);
        }
        rclcpp::spin_some(node);
        rate.sleep();
    }
    rclcpp::shutdown();
    const bool passed = ok && received == 6;
    std::cout << (passed ? "ENDPOINT_ROUNDTRIP_OK" : "ENDPOINT_ROUNDTRIP_FAILED")
              << " " << received << " of 6 messages" << (ok ? "" : ", wrong values") << std::endl;
    return passed ? 0 : 1;
}

/**
 * @file dds_interface.cpp
 * @brief definitions of the DDS hardware interface
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-21
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_interface.hpp"
#include "hardware/dds_endpoints.hpp"

#include <rclcpp/time.hpp>  // rclcpp::Time

#include <cstring>
#include <functional>
#include <iostream>
#include <unistd.h>

bool DdsInterface::IsDataUpdatedFinished() {
    bool res = data_updated_[0];
    for (int i = 0; i < dof_num_; ++i) {
        res = res & data_updated_[i];
    }
    return res;
}

void DdsInterface::ResetPositionOffset() {
    memset(data_updated_, 0, dof_num_ * sizeof(bool));
    this->SetJointCommand(MatXf::Zero(dof_num_, 5));
    usleep(100 * 1000);
    VecXf last_joint_pos = this->GetJointPosition();
    VecXf current_joint_pos = this->GetJointPosition();
    int cnt = 0;
    while (!IsDataUpdatedFinished()) {
        ++cnt;
        this->RefreshRobotData();
        s10_dds::SpinSome(this->get_node());
        current_joint_pos = this->GetJointPosition();

        for (int i = 0; i < dof_num_; ++i) {
            if (!data_updated_[i] && current_joint_pos(i) != last_joint_pos(i)) {
                data_updated_[i] = true;
            }
        }
        last_joint_pos = current_joint_pos;
        usleep(1000);
        if (cnt == 10000) {
            std::cout << data_updated_ << std::endl;
            std::cout << "joint data update is not finished\n";
        }
    }
    for (int i = 1; i < dof_num_; i += 4) {
        if (current_joint_pos(i) < -210. / 180. * M_PI) {
            pos_offset_[i] = pos_offset_[i] + 360.;
            std::cout << "joint " << i << " offset is changed to " << pos_offset_[i] << "\n";
        } else if (current_joint_pos(i) > 90. / 180. * M_PI) {
            pos_offset_[i] = pos_offset_[i] - 360.;
            std::cout << "joint " << i << " offset is changed to " << pos_offset_[i] << "\n";
        }
    }
    for (int i = 0; i < dof_num_; ++i) {
        joint_config_[i].dir = joint_dir_[i];
        joint_config_[i].offset = Deg2Rad(pos_offset_[i]);
    }
}

DdsInterface::DdsInterface(const std::string &robot_name, const int &dof_num) : RobotInterface(robot_name, dof_num) {
    std::cout << robot_name << " is using Ecan Hardware Interface" << std::endl;
    joint_pos_ = VecXf::Zero(dof_num_);
    joint_vel_ = VecXf::Zero(dof_num_);
    joint_tau_ = VecXf::Zero(dof_num_);
    motor_temperture_ = VecXf::Zero(dof_num_);
    driver_temperture_ = VecXf::Zero(dof_num_);

    pos_offset_ = new float[dof_num_];
    joint_dir_ = new float[dof_num_];
    data_updated_ = new bool[dof_num_];
    joint_config_ = new JointConfig[dof_num_];
    control_word = new uint16_t[4];

    driver_status_.resize(dof_num_);
    joint_data_id_.resize(dof_num_);
    battery_data_.resize(BATTERY_DATA_SIZE);

    // one translation unit per topic, see dds_endpoints.hpp
    joint_cmd_pub_ = s10_dds::MakeJointsCmdPublisher(*node_, 10);
    joint_data_sub_ = s10_dds::MakeJointsDataSubscription(*node_, 10,
                          [this](drdds::msg::JointsData::SharedPtr msg) { Handler(msg); });
    imu_data_sub_ = s10_dds::MakeImuDataSubscription(*node_, 10,
                          [this](drdds::msg::ImuData::SharedPtr msg) { HandlerIMU(msg); });
    health_data_sub_ = s10_dds::MakeBatteryDataSubscription(*node_, 10,
                          [this](drdds::msg::BatteryData::SharedPtr msg) { HandlerHealth(msg); });
    
    sleep(1);

    control_word[0] = kIndexDisable;
    control_word[1] = kIndexErrorReset;
    control_word[2] = kIndexEnable;
    control_word[3] = kIndexGetStatusWord;
    ResetJointError();
}

DdsInterface::~DdsInterface() {
    delete[] pos_offset_;
    delete[] joint_dir_;
    delete[] data_updated_;
    delete[] joint_config_;
}

void DdsInterface::Start() {
}

void DdsInterface::Stop() {
}

double DdsInterface::GetInterfaceTimeStamp() {
    return ri_ts_;
}

VecXf DdsInterface::GetJointPosition() {
    return joint_pos_;
}

VecXf DdsInterface::GetJointVelocity() {
    return joint_vel_;
}

VecXf DdsInterface::GetJointTorque() {
    return joint_tau_;
}

Vec3f DdsInterface::GetImuRpy() {
    return rpy_;
}

Vec3f DdsInterface::GetImuAcc() {
    return acc_;
}

Vec3f DdsInterface::GetImuOmega() {
    return omega_body_;
}

VecXf DdsInterface::GetContactForce() {
    return VecXf::Zero(4);
}

void DdsInterface::ResetJointError() {
    auto msg = drdds::msg::JointsDataCmd();

    for (int j = 0; j < 4; ++j) {
        for (int i = 0; i < dof_num_; ++i) {
            msg.data.joints_data[i].position = 0;
            msg.data.joints_data[i].velocity = 0;
            msg.data.joints_data[i].torque = 0;
            msg.data.joints_data[i].kp = 0;
            msg.data.joints_data[i].kd = 0;
            msg.data.joints_data[i].control_word = control_word[j];
        }
        std::cout << "ResetJointError publish!! \n" << std::endl;
        s10_dds::PublishJointsCmd(joint_cmd_pub_, msg);
        usleep(10 * 1000);
    }
}

void DdsInterface::SetJointCommand(Eigen::Matrix<float, Eigen::Dynamic, 5> input) {
    joint_cmd_ = input;
    auto msg = drdds::msg::JointsDataCmd();

    for (int i = 0; i < dof_num_; ++i) {
        msg.data.joints_data[i].position =
                    (input(i, 1) - joint_config_[i].offset) * joint_config_[i].dir;
        msg.data.joints_data[i].velocity = input(i, 3) * joint_dir_[i];
        msg.data.joints_data[i].torque = input(i, 4) * joint_dir_[i];
        msg.data.joints_data[i].kp = input(i, 0);
        msg.data.joints_data[i].kd = input(i, 2);
        msg.data.joints_data[i].control_word = kIndexMotorControl;
    }
    std::cout << "SetJointCommand publish!! \n" << std::endl;
    s10_dds::PublishJointsCmd(joint_cmd_pub_, msg);
}

VecXf DdsInterface::GetMotorTemperture() {
    return motor_temperture_;
}

VecXf DdsInterface::GetDriverTemperture() {
    return driver_temperture_;
}

double DdsInterface::GetImuTimestamp() {
    return imu_ts_;
}

std::vector<uint16_t> DdsInterface::GetBatteryData() {
    return battery_data_;
}

std::vector<uint16_t> DdsInterface::GetDriverStatusWord() {
    return driver_status_;
}

std::vector<uint16_t> DdsInterface::GetJointDataID() {
    return joint_data_id_;
}

void DdsInterface::RefreshRobotData() {
}

void DdsInterface::Handler(const drdds::msg::JointsData::SharedPtr msg) {
    ++run_cnt_;
    for (int i = 0; i < dof_num_; ++i) {
        joint_pos_(i) = msg->data.joints_data[i].position * joint_dir_[i] + pos_offset_[i] / 180. * M_PI;
        joint_vel_(i) = msg->data.joints_data[i].velocity * joint_dir_[i];
        joint_tau_(i) = msg->data.joints_data[i].torque * joint_dir_[i];
        motor_temperture_(i) = float(msg->data.joints_data[i].motion_temp);
        driver_temperture_(i) = float(msg->data.joints_data[i].driver_temp);
        driver_status_[i] = msg->data.joints_data[i].status_word;
        joint_data_id_[i] = uint16_t(run_cnt_);
    }
    ri_ts_ = rclcpp::Time(msg->header.stamp).seconds();
}

void DdsInterface::HandlerIMU(const drdds::msg::ImuData::SharedPtr msg) {
    rpy_ = Vec3f(Deg2Rad(msg->data.roll), Deg2Rad(msg->data.pitch), Deg2Rad(msg->data.yaw));
    acc_ << msg->data.acc_x, msg->data.acc_y, msg->data.acc_z;
    omega_body_ << msg->data.omega_x, msg->data.omega_y, msg->data.omega_z;
    imu_ts_ = rclcpp::Time(msg->header.stamp).seconds();
}

void DdsInterface::HandlerHealth(const drdds::msg::BatteryData::SharedPtr msg) {
    battery_data_[0] = uint8_t(msg->data[0].battery_level);
    remain_bat = battery_data_[0] / 100;
    battery_info_[0].battery_level = msg->data[0].battery_level;
}

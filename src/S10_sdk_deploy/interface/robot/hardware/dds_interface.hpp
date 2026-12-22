/**
 * @file dds_hardware_interface.hpp
 * @brief hardware interface for dds
 * @author DeepRobotics
 * @version 1.0
 * @date 2025-11-07
 * 
 * @copyright Copyright (c) 2025  DeepRobotics
 * 
 */

#pragma once


#include "common_types.h"
#include "basic_function.hpp"
#include "robot_interface.h"
#include "dds_types.h"
#include "rclcpp/rclcpp.hpp"
#include "hardware/dds_endpoints.hpp"

#include "drdds/msg/joints_data.hpp"
#include "drdds/msg/joints_data_cmd.hpp"
#include "drdds/msg/imu_data.hpp"
#include "drdds/msg/battery_data.hpp"

using namespace dds;
using namespace interface;

struct JointConfig {
    float dir;
    float offset;
};


class DdsInterface : public interface::RobotInterface{
protected:
    double ri_ts_, imu_ts_;
    Vec3f omega_body_, rpy_, acc_;
    VecXf joint_pos_, joint_vel_, joint_tau_;
    VecXf motor_temperture_, driver_temperture_;
    float *pos_offset_;
    float *joint_dir_;
    bool *data_updated_;
    uint16_t *control_word;

    JointConfig *joint_config_;
    std::vector<uint16_t> driver_status_;
    std::vector<uint16_t> joint_data_id_;
    BatteryInfo_dds battery_info_[2];
    std::vector<uint16_t> battery_data_;

    double time_stamp_;
    float remain_bat;

    s10_dds::PublisherOf<drdds::msg::JointsDataCmd> joint_cmd_pub_;
    s10_dds::SubscriptionOf<drdds::msg::JointsData> joint_data_sub_;
    s10_dds::SubscriptionOf<drdds::msg::ImuData> imu_data_sub_;
    s10_dds::SubscriptionOf<drdds::msg::BatteryData> health_data_sub_;


    bool IsDataUpdatedFinished();

    void ResetPositionOffset();

public:
    int run_cnt_ = 0;

    DdsInterface(const std::string &robot_name, const int &dof_num);

    virtual ~DdsInterface();

    virtual void Start();

    virtual void Stop();

    virtual double GetInterfaceTimeStamp();

    virtual VecXf GetJointPosition();

    virtual VecXf GetJointVelocity();

    virtual VecXf GetJointTorque();

    virtual Vec3f GetImuRpy();

    virtual Vec3f GetImuAcc();

    virtual Vec3f GetImuOmega();

    virtual VecXf GetContactForce();

    virtual void ResetJointError();

    virtual void SetJointCommand(Eigen::Matrix<float, Eigen::Dynamic, 5> input);

    virtual VecXf GetMotorTemperture();

    virtual VecXf GetDriverTemperture();

    virtual double GetImuTimestamp();

    virtual std::vector<uint16_t> GetBatteryData();

    virtual std::vector<uint16_t> GetDriverStatusWord();

    virtual std::vector<uint16_t> GetJointDataID();

    virtual void RefreshRobotData();

    virtual void Handler(const drdds::msg::JointsData::SharedPtr msg);

    void HandlerIMU(const drdds::msg::ImuData::SharedPtr msg);

    void HandlerHealth(const drdds::msg::BatteryData::SharedPtr msg);
};

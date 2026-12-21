/**
 * @file robot_interface.cpp
 * @brief definition of the RobotInterface constructor, the only place in
 *        the interfaces that creates the ROS 2 node
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-21
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "robot_interface.h"
#include "rclcpp/rclcpp.hpp"

namespace interface{

RobotInterface::RobotInterface(const std::string& robot_name, int dof_num):robot_name_(robot_name), dof_num_(dof_num){
    start_flag_ = true;
    joint_cmd_ = Eigen::Matrix<float, Eigen::Dynamic, 5>::Zero(dof_num_, 5);
    node_ = std::make_shared<rclcpp::Node>("rl_deploy");

}

};

/**
 * @file udp_server.hpp
 * @brief udp server
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-01-07
 *
 * @copyright Copyright (c) 2025  DeepRobotics
 *
 */

#pragma once

#include <atomic>
#include <cstring>
#include <functional>
#include <iomanip>
#include <iostream>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "common_types.h"
#include "multi_pkt_frame.hpp"
#include "thread_pool.hpp"

#define UDP_PORT 30004
#define IP "0.0.0.0"
#define UDP_BUFFER_SIZE 1024 * 32

class ThreadPool;
class GamepadInterface;

class UdpServer {
public:
    UdpServer(GamepadInterface* gp);

    ~UdpServer();

private:
    bool Init();

    void RecvLoop();

    void dealMultiPacket(int socket, frameInfo_t& frameInfo, std::shared_ptr<std::vector<char>> data,
                         const sockaddr_in& clientAddr);

    void dataHandle(int socket, std::shared_ptr<std::vector<char>> data, int dataLen, const sockaddr_in& clientAddr);

    void sendData(int socket, const char* data, int dataLen, const sockaddr_in& clientAddr);

private:
    int mFd = -1;
    std::atomic<bool> mIsRunning_{false};
    std::thread mServerThread_;

    std::unique_ptr<ThreadPool> mThreadPool_;
    std::unique_ptr<MultiPktFrame> mPktFrame_;
    std::unique_ptr<GamepadInterface> mGamepadInterface_;
};

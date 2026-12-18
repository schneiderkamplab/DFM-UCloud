#pragma once
#include <flutter/binary_messenger.h>
#include <windows.h>
void InstallLogin(flutter::BinaryMessenger* messenger, HWND owner);
void CancelLogin();

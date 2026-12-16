#ifndef RUNNER_GAMEPADS_H_
#define RUNNER_GAMEPADS_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <memory>
#include <string>

// XInput reads Xbox-style controllers; PlayStation, Switch Pro and plain USB ones go through winmm.
// Neither notifies, so they are polled (16 ms with a controller, 4x/s without), probing empty slots
// a few at a time because probing is slow.
class Gamepads {
 public:
  Gamepads(flutter::BinaryMessenger* messenger, HWND window);
  ~Gamepads();

  Gamepads(const Gamepads&) = delete;
  Gamepads& operator=(const Gamepads&) = delete;

  // The window's WM_TIMER with this id is Poll's.
  static constexpr UINT_PTR kTimerId = 0x5650;

  void Poll();

 private:
  static constexpr int kXInputSlots = 4;
  static constexpr UINT kJoysticks = 16;

  struct Joystick {
    bool connected = false;
    WORD maker = 0;
    UINT x_min = 0, x_max = 65535, y_min = 0, y_max = 65535;
  };

  void SetOn(bool on);
  void SetInterval(UINT ms);
  void LetGo();
  void Probe(bool all);
  bool ProbeJoystick(UINT id);
  void Send(const char* method, flutter::EncodableValue args);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  HMODULE xinput_ = nullptr;
  HMODULE winmm_ = nullptr;
  FARPROC xinput_get_state_ = nullptr;
  FARPROC joy_get_pos_ex_ = nullptr;
  FARPROC joy_get_dev_caps_ = nullptr;

  bool on_ = false;
  bool in_front_ = false;
  // back in front: what is held at that moment was pressed for another window, so it is taken
  // as the resting state rather than as new presses
  bool rebaseline_ = false;
  UINT interval_ = 0;
  ULONGLONG next_probe_ = 0;
  int probe_round_ = 0;

  bool xinput_connected_[kXInputSlots] = {};
  bool xinput_lt_[kXInputSlots] = {};
  bool xinput_rt_[kXInputSlots] = {};
  Joystick joysticks_[kJoysticks];

  uint32_t held_ = 0;
  double stick_x_ = 0, stick_y_ = 0;
  std::string connected_;
};

#endif  // RUNNER_GAMEPADS_H_

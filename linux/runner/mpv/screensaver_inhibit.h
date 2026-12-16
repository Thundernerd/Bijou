#pragma once

namespace vyse {

// Tries org.freedesktop.ScreenSaver, then org.gnome.SessionManager (Cinnamon, MATE, GNOME).
class ScreensaverInhibitor {
 public:
  void Acquire(const char* reason);
  void Release();

 private:
  unsigned int cookie_ = 0;
  int mode_ = 0;  // 0 none, 1 freedesktop, 2 session manager
};

}  // namespace vyse

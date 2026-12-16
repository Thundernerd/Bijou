#ifndef VYSE_LINUX_MPV_PLANE_RENDER_EXECUTOR_H_
#define VYSE_LINUX_MPV_PLANE_RENDER_EXECUTOR_H_

#include <glib.h>

#include <condition_variable>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

namespace mpv {

// Only the GL render/swap runs here; all other plane state stays on the main thread.
// Completions are delivered even after ShutdownAndJoin, so they must guard
// against torn-down state.
class PlaneRenderExecutor {
 public:
  using Job = std::function<bool()>;
  // Runs on the GLib main context that was thread-default at construction.
  using Completion = std::function<void(bool)>;

  PlaneRenderExecutor();
  ~PlaneRenderExecutor();

  PlaneRenderExecutor(const PlaneRenderExecutor&) = delete;
  PlaneRenderExecutor& operator=(const PlaneRenderExecutor&) = delete;

  bool Post(Job job, Completion completion);

  /// Returns false when a wedged worker was detached; the caller must then leak,
  /// not free, what the job may still touch.
  bool ShutdownAndJoin(unsigned int timeout_ms);

 private:
  // Shared with the worker so an abandoned worker still stands on live memory.
  struct Shared {
    ~Shared();

    GMainContext* completion_context = nullptr;
    std::mutex mutex;
    std::condition_variable wake;
    std::condition_variable idle;
    std::deque<std::pair<Job, Completion>> jobs;
    bool running_job = false;
    bool quitting = false;
  };

  static void Run(const std::shared_ptr<Shared>& shared);

  std::shared_ptr<Shared> shared_;
  std::thread thread_;
  bool abandoned_ = false;
};

}  // namespace mpv

#endif  // VYSE_LINUX_MPV_PLANE_RENDER_EXECUTOR_H_

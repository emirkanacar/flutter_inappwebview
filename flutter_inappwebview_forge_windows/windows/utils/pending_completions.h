#ifndef FLUTTER_INAPPWEBVIEW_PLUGIN_UTIL_PENDING_COMPLETIONS_H_
#define FLUTTER_INAPPWEBVIEW_PLUGIN_UTIL_PENDING_COMPLETIONS_H_

#include <cstdint>
#include <functional>
#include <map>
#include <mutex>
#include <string>

namespace flutter_inappwebview_plugin
{
  // Completion handlers of asynchronous WebView2 calls (script evaluation)
  // that have not been answered yet.
  //
  // WebView2 does not invoke the completion of a pending call after the
  // controller is closed, so a Dart Future waiting on it would never
  // complete. The owner calls completeAll() when it is disposed; each
  // handler then runs exactly once, either from WebView2 (take) or from
  // completeAll, never both. Shared by pointer so a late WebView2 callback
  // can find out that its handler was already completed without touching
  // the disposed owner.
  class PendingCompletions
  {
  public:
    using Handler = std::function<void(std::string)>;

    // Registers handler and returns its id, or 0 when completeAll() already
    // ran (the caller then completes the handler itself). completeAll()
    // passes disposedValue to it.
    uint64_t add(Handler handler, std::string disposedValue)
    {
      std::lock_guard<std::mutex> lock(mutex_);
      if (closed_) {
        return 0;
      }
      const auto id = ++nextId_;
      handlers_.emplace(id, Entry{ std::move(handler), std::move(disposedValue) });
      return id;
    }

    // Removes and returns the handler of id; empty if it already completed.
    Handler take(const uint64_t id)
    {
      std::lock_guard<std::mutex> lock(mutex_);
      auto it = handlers_.find(id);
      if (it == handlers_.end()) {
        return nullptr;
      }
      auto handler = std::move(it->second.handler);
      handlers_.erase(it);
      return handler;
    }

    bool closed() const
    {
      std::lock_guard<std::mutex> lock(mutex_);
      return closed_;
    }

    // Completes every pending handler with its disposed value and refuses
    // new ones. Idempotent. Handlers run outside the lock, in call order.
    void completeAll()
    {
      std::map<uint64_t, Entry> handlers;
      {
        std::lock_guard<std::mutex> lock(mutex_);
        closed_ = true;
        handlers.swap(handlers_);
      }
      for (auto& [id, entry] : handlers) {
        if (entry.handler) {
          entry.handler(entry.disposedValue);
        }
      }
    }

  private:
    struct Entry
    {
      Handler handler;
      std::string disposedValue;
    };

    mutable std::mutex mutex_;
    std::map<uint64_t, Entry> handlers_;
    uint64_t nextId_ = 0;
    bool closed_ = false;
  };
}

#endif //FLUTTER_INAPPWEBVIEW_PLUGIN_UTIL_PENDING_COMPLETIONS_H_

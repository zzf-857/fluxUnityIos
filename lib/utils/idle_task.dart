import 'dart:async';

import 'package:flutter/scheduler.dart';

/// [scheduleIdleTask] 的取消句柄。
///
/// 持有当前在途的礼让定时器。[cancel] 后既不再重排、也不会执行任务，
/// 且**定时器对象本身被真正取消** —— `isCanceled` 回调只能让任务体变成
/// 空操作，在途 timer 仍然挂在事件循环上，widget 测试收尾时会因此报
/// `Pending timers`。需要随 State 生命周期收敛的调用方应在 dispose 里
/// 调用本方法。
class IdleTaskHandle {
  IdleTaskHandle._();

  Timer? _timer;
  bool _canceled = false;

  bool get isCanceled => _canceled;

  void _arm(Duration delay, void Function() body) {
    if (_canceled) return;
    _timer = Timer(delay, body);
  }

  /// 取消在途礼让定时器,任务不再执行。可重复调用。
  void cancel() {
    _canceled = true;
    _timer?.cancel();
    _timer = null;
  }
}

/// 空闲任务调度:替代 `SchedulerBinding.scheduleTask(..., Priority.idle)`。
///
/// Flutter 3.44 的 `handleEventLoopCallback` 在队首任务因优先级不足被拒绝
/// 执行时仍返回 true,`_runTasks` 便用零延时 Timer 无限重排自己——只要
/// 队列里躺着一个 idle 任务且页面存在持续动画(transientCallbackCount>0,
/// 如着色器背景/加载动画),事件循环就退化为全速忙等,UI 线程被活锁
/// (实测每秒 9~18 万条空消息)。这里用 8ms 定时器链自实现"空闲礼让",
/// 完全不进框架任务队列。
///
/// 语义:动画进行中每 8ms 探测一次(代价可忽略),动画停止后执行;
/// 连续礼让超过 [maxDeferral] 后强制执行,避免常驻动画把任务饿死。
///
/// 返回的 [IdleTaskHandle] 可在 dispose 时 [IdleTaskHandle.cancel],
/// 真正撤下在途定时器。[isCanceled] 仍保留:它按代际拦截任务体,
/// 供不便持有句柄的重排链复用。
IdleTaskHandle scheduleIdleTask(
  void Function() task, {
  bool Function()? isCanceled,
  Duration maxDeferral = const Duration(seconds: 2),
}) {
  final handle = IdleTaskHandle._();
  final deadline = DateTime.now().add(maxDeferral);
  void attempt() {
    handle._arm(const Duration(milliseconds: 8), () {
      if (handle.isCanceled) return;
      if (isCanceled?.call() ?? false) return;
      if (SchedulerBinding.instance.transientCallbackCount > 0 &&
          DateTime.now().isBefore(deadline)) {
        attempt();
        return;
      }
      task();
    });
  }

  attempt();
  return handle;
}

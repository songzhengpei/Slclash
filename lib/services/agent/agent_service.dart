import 'agent_data_source.dart';
import 'agent_override_source.dart';
import 'agent_prompts.dart';
import 'agent_tools_override.dart';
import 'agent_tools_readonly.dart';
import 'agent_tools_runtime.dart';
import 'agent_tools_trace.dart';
import 'mcp_http_server.dart';
import 'mcp_log_buffer.dart';
import 'mcp_protocol.dart';

/// Inert until explicitly started. One buffer and one listener per service.
class AgentService {
  AgentService({
    AgentDataSource source = const SlClashAgentDataSource(),
    AgentOverrideSource overrides = const SlClashOverrideSource(),
    DateTime Function()? now,
    McpServerConfig config = const McpServerConfig(),
    Duration toolTimeout = const Duration(seconds: 20),
  }) {
    _overrides = AgentOverrideTools(overrides, toolTimeout, now: now);
    protocol = McpProtocol(
      tools: [
        ...AgentReadonlyTools(source, logs).tools,
        ...AgentRuntimeTools(source, toolTimeout, () => _generation).tools,
        traceTargetTool(source, logs),
        ..._overrides.tools,
      ],
      prompts: agentPrompts,
      allowSecrets: config.allowSecrets,
      toolTimeout: toolTimeout,
    );
    _server = McpHttpServer(protocol, config: config);
  }

  final logs = McpLogBuffer();
  late final McpProtocol protocol;
  late final AgentOverrideTools _overrides;
  late final McpHttpServer _server;
  bool get running => _server.running;

  Future<void> _pending = Future.value();
  int _generation = 0;

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((Object _) {});
    return next;
  }

  Future<void> start() => _enqueue(() async {
    await _server.start();
    logs.start();
  });

  Future<void> stop() => _enqueue(() async {
    _generation++;
    _overrides.invalidate();
    try {
      await _server.stop();
    } finally {
      logs.stop();
    }
  });
}

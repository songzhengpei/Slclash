import 'agent_data_source.dart';
import 'agent_prompts.dart';
import 'agent_tools_readonly.dart';
import 'mcp_http_server.dart';
import 'mcp_log_buffer.dart';
import 'mcp_protocol.dart';

/// Inert until explicitly started. One buffer and one listener per service.
class AgentService {
  AgentService({
    AgentDataSource source = const SlClashAgentDataSource(),
    McpServerConfig config = const McpServerConfig(),
    Duration toolTimeout = const Duration(seconds: 20),
  }) {
    protocol = McpProtocol(
      tools: AgentReadonlyTools(source, logs).tools,
      prompts: agentPrompts,
      toolTimeout: toolTimeout,
    );
    _server = McpHttpServer(protocol, config: config);
  }

  final logs = McpLogBuffer();
  late final McpProtocol protocol;
  late final McpHttpServer _server;
  bool get running => _server.running;

  Future<void> start() async {
    await _server.start();
    logs.start();
  }

  Future<void> stop() async {
    try {
      await _server.stop();
    } finally {
      logs.stop();
    }
  }
}

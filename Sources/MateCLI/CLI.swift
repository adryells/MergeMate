import Foundation
import MateCore

enum Failure: String, Error {
  case invalidArguments, missingProject, unknownTool, notFoundOrAmbiguous, unverified
}
typealias Object = [String: Any]
func encode(_ value: Any) -> String {
  guard
    let data = try? JSONSerialization.data(
      withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
  else { return "{}" }
  return String(decoding: data, as: UTF8.self)
}
struct Config {
  let repos: [String], demo: Bool, deploy: Bool, json: Bool, command: String, pr: Int?, team: Bool,
    agents: Bool
  init(_ input: [String]) throws {
    var args = input
    command = args.first ?? "help"
    if !args.isEmpty { args.removeFirst() }
    agents = args.contains("--agents")
    demo = args.contains("--demo")
    deploy = args.contains("--deploy")
    team = args.contains("--team")
    json = args.contains("--json")
    var names = [String]()
    var number: Int?
    while let arg = args.first {
      args.removeFirst()
      switch arg {
      case "--repo":
        guard let raw = args.first, let id = repositoryName(raw) else {
          throw Failure.invalidArguments
        }
        names.append(id)
        args.removeFirst()
      case "--demo", "--team", "--deploy", "--json", "--agents": break
      default:
        guard let n = Int(arg), n > 0 else { throw Failure.invalidArguments }
        number = n
      }
    }
    pr = number
    if names.isEmpty && command != "mcp",
      let data = UserDefaults(suiteName: "local.ghpainel.monitor")?.data(forKey: "options"),
      let settings = try? JSONSerialization.jsonObject(with: data) as? Object
    {
      names = settings["repos"] as? [String] ?? []
    }
    repos = repositories(names) ?? []
  }
}
actor Reader {
  let config: Config
  var cache = [Repo]()
  var account = ""
  var refreshed = Date.distantPast
  var baselines = [String: [String: String]]()
  init(_ config: Config) { self.config = config }
  func read(_ command: String, number: Int? = nil, project: String? = nil) async throws -> Object {
    if command == "agents" {
      guard config.agents || config.demo else { throw Failure.invalidArguments }
      let allowed = config.repos.filter { project == nil || $0 == project }
      let tasks =
        config.demo
        ? [
          AgentTask(
            id: "cache-index", repo: "orbit/studio", agent: "Codex", state: "needs_input", pr: 1041,
            updated: Date())
        ] : Bridge.tasks(repos: allowed)
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      return ["agents": try JSONSerialization.jsonObject(with: encoder.encode(tasks))]
    }
    if config.demo {
      account = "nova"
      cache = Demo.rows()
    } else if refreshed.timeIntervalSinceNow < -30 {
      guard !config.repos.isEmpty else { throw Failure.missingProject }
      let me = try await GH.account()
      if me != account {
        cache = []
        baselines.removeAll()
      }
      account = me
      var result = [Repo]()
      for id in config.repos {
        let previous = cache.first { $0.id == id } ?? Repo(id: id)
        let period = previous.cachedWindow ?? WindowRange()
        result.append(await previous.refresh(false, me: me, window: period, deploy: config.deploy))
      }
      cache = result
      refreshed = Date()
    }
    let rows = cache.filter { project == nil || $0.id == project }.map {
      $0.scoped(to: config.team ? "*" : "@me", me: account)
    }
    guard !rows.isEmpty else { throw Failure.missingProject }
    let cards = rows.flatMap { $0.decisions() }
    let chosen: [Decision]
    switch command {
    case "changes":
      let key = project ?? "*"
      let now = Dictionary(
        cards.map { ($0.id, $0.fingerprint) }, uniquingKeysWith: { _, last in last })
      guard rows.allSatisfy({ !$0.overdueSources }) else { throw Failure.unverified }
      let previous = baselines.updateValue(now, forKey: key)
      return [
        "baseline": previous == nil,
        "changed": now.keys.filter { previous?[$0] != now[$0] && previous != nil }.sorted(),
        "removed": (previous ?? [:]).keys.filter { now[$0] == nil }.sorted(),
      ]
    case "inbox": chosen = cards.filter(\.actionable)
    case "failures": chosen = cards.filter { $0.priority == 0 }
    case "status", "watch": chosen = cards
    case "context":
      guard let number else { throw Failure.invalidArguments }
      let matches = cards.filter { $0.number == number }
      guard matches.count == 1, let item = matches.first,
        let repo = rows.first(where: { $0.id == item.repo }), !repo.stalePR
      else { throw Failure.notFoundOrAmbiguous }
      if !config.demo {
        let head = try await repo.currentHead(number)
        guard head == item.sha else { throw Failure.unverified }
      }
      return ["context": item.context]
    case "deployments":
      guard config.deploy || config.demo else { throw Failure.invalidArguments }
      return [
        "deployments": rows.flatMap { repo in
          repo.deliveries.map {
            ["project": repo.id, "sha": $0.sha, "environment": $0.environment, "state": $0.state]
          }
        }, "issues": rows.flatMap(\.issues),
      ]
    default: throw Failure.unknownTool
    }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return [
      "items": try JSONSerialization.jsonObject(with: encoder.encode(chosen)),
      "issues": rows.flatMap(\.issues),
      "active": rows.flatMap(\.runs).filter { $0.phase.active }.count,
      "unverified": rows.flatMap(\.prs).filter {
        $0.policy?.complete != true || $0.validationFailed
      }.count,
    ]
  }
}
enum MCP {
  static let tools = [
    "changes": "Changes since previous call in this session", "agents": "Opt-in local task events",
    "status": "PR and workflow overview",
    "inbox": "Pending decisions", "failures": "Blockers and failed deliveries",
    "context": "Reviewable evidence for one PR", "deployments": "Deployment history when enabled",
  ]
  static func reply(_ request: Object, _ reader: Reader) async -> Object? {
    guard let id = request["id"] else { return nil }
    var response: Object = ["jsonrpc": "2.0", "id": id]
    let params = request["params"] as? Object ?? [:]
    switch request["method"] as? String {
    case "initialize":
      let version = params["protocolVersion"] as? String ?? ""
      response["result"] = [
        "protocolVersion": ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"].contains(
          version) ? version : "2025-06-18", "capabilities": ["tools": Object()],
        "serverInfo": ["name": "mergemate", "version": "0.6.0"],
      ]
    case "ping": response["result"] = Object()
    case "tools/list":
      let items: [Object] = tools.keys.sorted().map { key in
        var fields: Object = ["repo": ["type": "string"]]
        if key == "context" { fields["number"] = ["type": "integer", "minimum": 1] as Object }
        let schema: Object = [
          "type": "object", "properties": fields, "additionalProperties": false,
          "required": key == "context" ? ["number"] : [],
        ]
        return [
          "name": key, "description": tools[key]!, "inputSchema": schema,
          "annotations": ["readOnlyHint": true, "destructiveHint": false],
        ]
      }
      response["result"] = ["tools": items]
    case "tools/call":
      guard let name = params["name"] as? String, tools[name] != nil else {
        response["error"] = ["code": -32602, "message": "Unknown tool"] as Object
        return response
      }
      let args = params["arguments"] as? Object ?? [:]
      guard args.keys.allSatisfy({ $0 == "repo" || ($0 == "number" && name == "context") }),
        args["repo"] == nil || args["repo"] is String, name != "context" || args["number"] is Int
      else {
        response["error"] = ["code": -32602, "message": "Invalid arguments"] as Object
        return response
      }
      do {
        let data = try await reader.read(
          name, number: args["number"] as? Int, project: args["repo"] as? String)
        response["result"] = ["content": [["type": "text", "text": encode(data)]]]
      } catch {
        response["result"] =
          [
            "isError": true,
            "content": [
              ["type": "text", "text": (error as? Failure)?.rawValue ?? "GitHub unavailable"]
            ],
          ] as Object
      }
    default: response["error"] = ["code": -32601, "message": "Unknown method"] as Object
    }
    return response
  }
}
@main struct CLI {
  static func printLine(_ value: String) {
    FileHandle.standardOutput.write(Data((value + "\n").utf8))
  }
  static func main() async {
    Language.english = true
    do {
      if CommandLine.arguments.dropFirst().first == "report" {
        let fields = Array(CommandLine.arguments.dropFirst(2))
        guard (4...5).contains(fields.count), fields.count == 4 || Int(fields[4]) != nil else {
          throw Failure.invalidArguments
        }
        try Bridge.write(
          AgentTask(
            id: fields[2], repo: fields[0], agent: fields[1], state: fields[3],
            pr: fields.count == 5 ? Int(fields[4]) : nil, updated: Date()))
        return
      }
      let config = try Config(Array(CommandLine.arguments.dropFirst()))
      let reader = Reader(config)
      if ["help", "--help", "-h"].contains(config.command) {
        printLine(
          "mergemate-cli status|inbox|failures|agents|watch|deployments|context NUMBER|mcp [--repo OWNER/REPO] [--team] [--deploy] [--agents] [--demo] [--json]"
        )
        return
      }
      if config.command == "mcp" {
        guard config.demo || !config.repos.isEmpty else { throw Failure.missingProject }
        while let line = readLine() {
          guard let input = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? Object
          else {
            printLine(
              #"{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Invalid JSON"}}"#)
            continue
          }
          if let result = await MCP.reply(input, reader) { printLine(encode(result)) }
        }
        return
      }
      repeat {
        let data = try await reader.read(config.command, number: config.pr)
        if config.json {
          printLine(encode(data))
        } else if let text = data["context"] as? String {
          printLine(text)
        } else if let items = data["items"] as? [Object] {
          printLine(
            "Active: \(data["active"] ?? 0) · unverified: \(data["unverified"] ?? 0) · items: \(items.count)"
          )
          for row in items {
            printLine(
              ["repo", "path", "reason", "title"].compactMap { row[$0] as? String }.joined(
                separator: "  "
              ).components(separatedBy: .controlCharacters).joined(separator: " "))
          }
          for issue in data["issues"] as? [String] ?? [] { printLine(issue) }
        } else {
          printLine(encode(data))
        }
        if config.command != "watch" { return }
        try await Task.sleep(for: .seconds(31))
      } while !Task.isCancelled
    } catch {
      let detail = (error as? Failure)?.rawValue ?? message(error)
      FileHandle.standardError.write(Data((detail + "\n").utf8))
      exit(1)
    }
  }
}

import { Accounts, McpServer, Provider, RemoteMcp } from "apps"
import { Effect, Layer } from "effect"
import { McpProtocol } from "effect/ai"

const endpoint = new URL("https://yt-studio.zaza.haahr.me/mcp")
const studio = Provider.apiKey({
  name: "YouTube Studio on Zaza",
  label: "YouTube Studio access key",
  hosts: [endpoint.host],
  guide: "Use the private access key for the YouTube Studio server running on Zaza. Keep Google OAuth credentials on the server.",
  check: RemoteMcp.check({ url: endpoint.href }),
})
const accounts = Accounts.declare({ user: { studio } })

export const app = RemoteMcp.proxy({
  url: endpoint.href,
  http: Effect.map(accounts.user.studio.mine, account => account.http),
}).pipe(
  Layer.provide(McpServer.layerHttpRequestScoped({
    name: "youtube-studio",
    version: "1.0.0",
    path: "/mcp",
    protocols: [McpProtocol.v2026_07_28],
    instructions: "Call list_channels first. Name the exact channel on every action. Use channel_brief for performance. Get approval before changing YouTube content. Uploads use files staged on Zaza.",
  })),
)

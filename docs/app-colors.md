# App Colors

For every app, web page, blog post and diagram. Grafana dashboards and kiosk pages follow [Dashboard Colors](../cluster/monitoring/dashboard-colors.md).

Colors are loud and flat. No pastels.

## Types of thing

One color marks each type of thing, so a kind looks the same everywhere. [Launchpad's `styles.css`](https://github.com/cujarrett/launchpad/blob/main/src/styles.css) is the source.

| Type | Color | Text on it | Kinds |
|---|---|---|---|
| App | `#8fff00` | `#161a21` | Spa, Api, Wordpress, GraphApi, FederatedGraph, Deployment, ConfigMap |
| Data | `#10122b` | `#ffffff` | Sql, NoSql, ObjectStorage, Cache |
| Workflow and messaging | `#ff2ec4` | `#161a21` | Topic, Subscription, WorkflowSpace |
| Security | `#4b22ff` | `#ffffff` | ManagedSecret, NetworkPolicy, ServiceAccount, Secret, IAM Role |
| Monitoring | `#19e0e6` | `#161a21` | ServiceMonitor, PrometheusRule, Prometheus, Grafana |
| Network | `#f7f3e3` | `#161a21` | HTTPRoute, Middleware, Service, Sidecar, ServiceEntry, PeerAuthentication, AuthorizationPolicy |

- **Two kinds of one type:** they share a color, and their names tell them apart.
- **Data tiles:** they get a thin light outline, because navy is close to the page color.
- **Results beside green app tiles:** success is white with a check mark, and a refusal is red with a cross.
- **Maps of who did what:** the team is `#8fff00`, the platform is `#19e0e6` and the third party is `#ff2ec4`, as on Launchpad's How it works page.

## Page

| Part | Color |
|---|---|
| Page | `#262c36` |
| Raised panel | `#2f3744` |
| Code panel | `#1c212a` |
| Border | `#465163` |
| Text | `#ffffff`, and `#aeb7c6` for quieter text |
| Main button | `#4a82ff` with `#161a21` text |

## Code

YAML, JSON and GraphQL use the colors of [Between Stars](https://github.com/cujarrett/between-stars), the VS Code theme.

| Part | Color |
|---|---|
| Key | `#8be9fd` |
| Text value | `#27ffd4` |
| Number, true, false | `#f2ff7a` |
| Colon, dash, keyword | `#ff79c6` |
| GraphQL type | `#ac75ff` |
| Comment | `#8191c2`, a lighter shade of the theme's so small text stays readable |

## mattjarrett.dev

Post titles, charts and skill bars can use any of these, including green, yellow, orange and red.

| Color | Hex |
|---|---|
| Lime | `#c8ff2e` |
| Cyan | `#19e0e6` |
| Blue | `#4a82ff` |
| Violet | `#7b2fff` |
| Magenta | `#ff2ec4` |
| Red | `#ff3b4a` |
| Orange | `#ff9d0a` |
| Yellow | `#ffd500` |

- **Homelab section:** purple, with plum `#2a1a3c` panels.
- **Posts:** each has its own title color and second chart color, set in `posts.ts`.
- **Live cluster charts:** the home page section is a small dashboard, so lime `#8fff00`, amber `#ffb300` and red `#ff3b4a` mean health there.

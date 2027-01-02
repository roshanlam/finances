import {
  AlertTriangle,
  CalendarHeart,
  FileText,
  FlaskConical,
  Gauge,
  LayoutDashboard,
  MessageSquareText,
  Monitor,
  Moon,
  Receipt,
  RefreshCw,
  Repeat,
  Search,
  Sheet,
  Sun,
} from "lucide-react"
import * as React from "react"
import { NavLink, Outlet, useLocation } from "react-router-dom"

import { ClientSwitcher } from "@/components/ClientSwitcher"
import { InstallHint } from "@/components/InstallHint"
import { PhoneShare } from "@/components/PhoneShare"
import { TrustPill } from "@/components/TrustPill"
import { Button } from "@/components/ui/button"
import {
  Skeleton,
  TooltipContent,
  TooltipProvider,
  TooltipRoot,
  TooltipTrigger,
} from "@/components/ui/misc"
import { useTheme, type Theme } from "@/hooks/useApi"
import { useReadOnly } from "@/hooks/useSession"
import { awayAsOf } from "@/lib/away"
import { DEMO } from "@/lib/demo"
import { dateLabel } from "@/lib/format"
import type { Summary } from "@/lib/types"
import { cn } from "@/lib/utils"

const NAV = [
  { to: "/", label: "Overview", icon: LayoutDashboard, end: true },
  { to: "/statements", label: "Statements", icon: FileText },
  { to: "/transactions", label: "Transactions", icon: Receipt },
  { to: "/subscriptions", label: "Subscriptions", icon: Repeat },
  { to: "/insights", label: "Insights", icon: Search },
  { to: "/ask", label: "Ask", icon: MessageSquareText },
  { to: "/plan", label: "Budgets & goals", icon: Gauge },
  { to: "/what-if", label: "What if", icon: FlaskConical },
  { to: "/wrapped", label: "Wrapped", icon: CalendarHeart },
]

function greeting(): string {
  const h = new Date().getHours()
  return h < 5 ? "Good night" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
}

/**
 * The frame every page sits in: a misty page, one big rounded frame, an icon
 * rail on the left (a floating glass bar on a phone), and the page's title set
 * large at the top.
 */
export function Shell({
  summary,
  loading,
  onRefresh,
}: {
  summary: Summary | null
  loading: boolean
  onRefresh: () => void
}) {
  const { theme, setTheme } = useTheme()
  const { pathname } = useLocation()
  const readOnly = useReadOnly()
  // The phone view cannot ask: questions need a key or a model on the computer.
  const nav = readOnly ? NAV.filter((n) => n.to !== "/ask") : NAV
  const current = NAV.find((n) => (n.end ? pathname === n.to : pathname.startsWith(n.to)))
  const title = current?.end ? greeting() : (current?.label ?? "Not found")

  // The phone bar scrolls sideways: keep the section you are on in view.
  const bar = React.useRef<HTMLElement>(null)
  React.useEffect(() => {
    bar.current
      ?.querySelector('[aria-current="page"]')
      ?.scrollIntoView({ block: "nearest", inline: "center" })
  }, [pathname])

  return (
    <TooltipProvider delayDuration={150}>
      <div className="min-h-dvh lg:p-4 min-[1700px]:p-6">
        <div className="relative mx-auto max-w-[1560px] lg:grid lg:min-h-[calc(100dvh-2rem)] lg:grid-cols-[5.25rem_minmax(0,1fr)] lg:rounded-[var(--radius-frame)] lg:bg-[var(--color-frame)] min-[1700px]:min-h-[calc(100dvh-3rem)]">
          {/* ---------------------------------------------------------- rail */}
          <aside className="sticky top-4 z-30 hidden h-[calc(100dvh-2rem)] flex-col items-center py-6 lg:flex min-[1700px]:top-6 min-[1700px]:h-[calc(100dvh-3rem)]">
            <NavLink
              to="/"
              aria-label="finances, from your statements"
              className="grid size-11 shrink-0 place-items-center rounded-[14px] bg-[var(--color-accent-deep)] text-xl font-light text-[var(--color-on-accent)] shadow-[var(--shadow-pill)]"
            >
              f
            </NavLink>

            <nav
              aria-label="Sections"
              className="no-scrollbar mt-8 grid min-h-0 flex-1 content-start gap-2 overflow-y-auto px-2 pb-2"
            >
              {nav.map(({ to, label, icon: Icon, end }) => (
                <TooltipRoot key={to}>
                  <TooltipTrigger asChild>
                    <NavLink
                      to={to}
                      end={end}
                      aria-label={label}
                      // A plain string: the tooltip trigger merges class names,
                      // and would turn NavLink's function form into text.
                      className={cn(
                        "grid size-12 place-items-center rounded-full transition-[background-color,color,transform] duration-200 active:scale-95",
                        to === current?.to
                          ? "bg-[var(--color-accent)] text-[var(--color-on-accent)]"
                          : "text-[var(--color-ink-muted)] hover:bg-[var(--color-surface)] hover:text-[var(--color-ink)]",
                      )}
                    >
                      <Icon className="size-[1.375rem]" strokeWidth={1.7} />
                    </NavLink>
                  </TooltipTrigger>
                  <TooltipContent side="right" className="rounded-full px-3 py-1.5 font-medium">
                    {label}
                  </TooltipContent>
                </TooltipRoot>
              ))}
            </nav>

            <ThemeToggle theme={theme} setTheme={setTheme} />
          </aside>

          {/* --------------------------------------------------------- main */}
          <div className="flex min-w-0 flex-col px-4 pt-[calc(1.25rem+env(safe-area-inset-top,0px))] pb-[calc(7rem+env(safe-area-inset-bottom,0px))] sm:px-6 lg:py-7 lg:pr-8 lg:pb-8 lg:pl-2">
            <header className="mb-6 flex flex-wrap items-end justify-between gap-x-6 gap-y-4">
              <div className="min-w-0">
                <h1 className="t-display text-[clamp(2.25rem,1.4rem+2.4vw,3.5rem)]">{title}</h1>
                {summary?.firstDate && (
                  <p className="tnum mt-2 text-sm text-[var(--color-ink-muted)]">
                    {dateLabel(summary.firstDate)} – {dateLabel(summary.lastDate)}
                    <span aria-hidden> · </span>
                    {summary.monthsCovered} months
                    <span aria-hidden> · </span>
                    {summary.accounts.length} account{summary.accounts.length === 1 ? "" : "s"}
                    <span aria-hidden> · </span>
                    {summary.transactions.toLocaleString()} rows
                  </p>
                )}
              </div>

              <div className="flex flex-wrap items-center gap-2">
                {loading && !summary ? (
                  <Skeleton className="h-6 w-28 rounded-full" />
                ) : (
                  summary && <TrustPill coverage={summary.coverage} />
                )}
                {DEMO ? (
                  <a
                    href="https://github.com/roshanlam/finances"
                    className="rounded-full bg-[var(--color-plane)] px-2.5 py-0.5 text-xs font-medium text-[var(--color-ink-secondary)] hover:text-[var(--color-ink)]"
                    title="Every number here is invented. Install it to read your own statements."
                  >
                    Demo, made-up data
                  </a>
                ) : (
                  readOnly && (
                    <span
                      className="rounded-full bg-[var(--color-plane)] px-2.5 py-0.5 text-xs font-medium text-[var(--color-ink-secondary)]"
                      title={
                        awayAsOf
                          ? "A copy your computer sent. It is replaced when the numbers there change."
                          : undefined
                      }
                    >
                      {awayAsOf
                        ? `Read-only, as of ${new Date(awayAsOf).toLocaleString(undefined, {
                            month: "short",
                            day: "numeric",
                            hour: "numeric",
                            minute: "2-digit",
                          })}`
                        : "Read-only"}
                    </span>
                  )
                )}
                <div className="flex items-center gap-1 rounded-full bg-[var(--color-surface)] p-1 shadow-[var(--shadow-pill)]">
                  {summary && summary.transactions > 0 && !awayAsOf && (
                    <Button variant="ghost" size="sm" asChild>
                      <a
                        href={DEMO ? `${import.meta.env.BASE_URL}demo-api/export.xlsx` : "/api/export.xlsx"}
                        download
                        aria-label="Download everything as an Excel workbook"
                        title="Transactions, months, categories, subscriptions and statements, one sheet each"
                      >
                        <Sheet />
                        <span className="hidden sm:inline">Excel</span>
                      </a>
                    </Button>
                  )}
                  {!DEMO && <PhoneShare />}
                  <Button
                    variant="ghost"
                    size="icon"
                    className="size-8"
                    onClick={onRefresh}
                    aria-label="Reload data"
                    title="Reload data"
                  >
                    <RefreshCw className={cn(loading && "animate-spin")} />
                  </Button>
                  <span className="lg:hidden">
                    <ThemeToggle theme={theme} setTheme={setTheme} compact />
                  </span>
                </div>
              </div>
            </header>

            <ClientSwitcher />

            <main className="min-w-0 flex-1">
              {readOnly && !DEMO && <InstallHint />}
              {summary && <FxNotice missing={summary.fxMissing} base={summary.currency} />}
              <Outlet />
            </main>

            <footer className="pt-8">
              <p className="text-xs text-[var(--color-ink-muted)]">
                Read from your own statements. Nothing leaves this machine unless you ask Claude or OpenAI.
              </p>
            </footer>
          </div>
        </div>

        {/* The rail is desktop-only; on a phone the sections float at the bottom. */}
        <nav
          ref={bar}
          aria-label="Sections"
          className="glass no-scrollbar fixed inset-x-3 bottom-[calc(0.75rem+env(safe-area-inset-bottom,0px))] z-40 flex gap-1 overflow-x-auto rounded-full p-1.5 lg:hidden"
        >
          {nav.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              className={({ isActive }) =>
                cn(
                  "flex min-w-[4.5rem] flex-1 flex-col items-center gap-0.5 rounded-full px-2 py-1.5 text-[11px] font-medium whitespace-nowrap transition-colors",
                  isActive
                    ? "bg-[var(--color-surface)] font-semibold text-[var(--color-accent-text)] shadow-[var(--shadow-pill)]"
                    : "text-[var(--color-ink-muted)]",
                )
              }
            >
              <Icon className="size-5" strokeWidth={1.7} />
              {label}
            </NavLink>
          ))}
        </nav>
      </div>
    </TooltipProvider>
  )
}

const THEMES: { value: Theme; icon: React.ElementType; label: string }[] = [
  { value: "light", icon: Sun, label: "Light" },
  { value: "dark", icon: Moon, label: "Dark" },
  { value: "system", icon: Monitor, label: "System" },
]

/** One round button that steps light, dark, system. */
function ThemeToggle({
  theme,
  setTheme,
  compact = false,
}: {
  theme: Theme
  setTheme: (t: Theme) => void
  compact?: boolean
}) {
  const i = Math.max(0, THEMES.findIndex((t) => t.value === theme))
  const { icon: Icon, label } = THEMES[i]
  const next = THEMES[(i + 1) % THEMES.length]
  const text = `Colour theme: ${label}. Switch to ${next.label.toLowerCase()}.`
  return (
    <button
      type="button"
      onClick={() => setTheme(next.value)}
      aria-label={text}
      title={text}
      className={cn(
        "grid shrink-0 place-items-center rounded-full text-[var(--color-ink-muted)] transition-[background-color,color,transform] duration-200 hover:text-[var(--color-ink)] active:scale-95",
        compact
          ? "size-8 hover:bg-[var(--color-plane)]"
          : "size-11 bg-[var(--color-surface)] shadow-[var(--shadow-pill)]",
      )}
    >
      <Icon className={compact ? "size-4" : "size-5"} strokeWidth={1.7} />
    </button>
  )
}

/**
 * Rows in a currency with no exchange rate are left out of every total rather
 * than added to the base currency as if they were the same money. Saying so on
 * every page keeps a smaller total from looking like a smaller life.
 */
function FxNotice({
  missing,
  base,
}: {
  missing: Record<string, number> | undefined
  base: string | undefined
}) {
  const entries = Object.entries(missing ?? {})
  if (entries.length === 0) return null
  return (
    <div
      role="status"
      className="mb-5 flex items-start gap-2.5 rounded-[var(--radius-card)] border border-[var(--color-warning)]/40 bg-[var(--color-warning)]/10 px-4 py-3 text-xs leading-relaxed"
    >
      <AlertTriangle className="mt-0.5 size-3.5 shrink-0" strokeWidth={1.75} aria-hidden />
      <div className="space-y-1">
        {entries.map(([cur, n]) => (
          <p key={cur}>
            <span className="tnum font-medium">
              {n.toLocaleString()} {cur}
            </span>{" "}
            {n === 1 ? "transaction isn't" : "transactions aren't"} counted in these{" "}
            {base ?? ""} totals — set a rate with{" "}
            <code className="rounded bg-[var(--color-surface)] px-1 py-0.5 font-mono">
              finances fx {cur}=&lt;rate&gt;
            </code>
          </p>
        ))}
      </div>
    </div>
  )
}

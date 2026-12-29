import { Link } from "react-router-dom"

import { ChartFrame } from "@/components/charts/ChartFrame"
import { Hint } from "@/components/ui/misc"
import { money, percent } from "@/lib/format"
import type { NeedsWants as NeedsWantsData, SpendGroup } from "@/lib/types"

/**
 * Needs and wants keep the two hues they have in the bar; the groups that are
 * neither share one quiet grey, because the question this card answers is
 * "need or want?", and a third and fourth colour would compete with it.
 */
const COLOR: Record<SpendGroup["key"], string> = {
  needs: "var(--color-series-1)",
  wants: "var(--color-series-2)",
  debt: "var(--color-baseline)",
  fees: "var(--color-baseline)",
  unsorted: "var(--color-baseline)",
}

const ABOUT: Record<SpendGroup["key"], string> = {
  needs:
    "Hard to stop: housing, utilities, phone and internet, groceries, transport, fuel, insurance, health, pharmacy, education, childcare and tax.",
  wants:
    "A choice each time: eating out, delivery, coffee, shopping, subscriptions, travel, entertainment and the like. Groceries are a need; a restaurant is a want.",
  debt: "Payments on loans and financed purchases. Owed, so not a choice this month, but not a living cost either.",
  fees: "Interest, late fees and bank charges. Money that bought nothing.",
  unsorted:
    "Charges with no category yet, or one typed in by hand. Give them a category and they move into needs or wants.",
}

/**
 * An average month in the words people budget in: what had to be paid, what
 * was chosen, and what is left.
 *
 * The bar is measured against income when income is known, so the empty end of
 * it is the money kept. Without income there is nothing to keep it against,
 * and the bar is the split of spending alone. Every segment is also written
 * out underneath, so nothing here is read off a colour.
 */
export function NeedsWants({ data }: { data: NeedsWantsData }) {
  const { groups, income, left, perMonth, months } = data
  const main = groups.filter((g) => g.key === "needs" || g.key === "wants")
  const rest = groups.filter((g) => g.key !== "needs" && g.key !== "wants")
  const restTotal = rest.reduce((s, g) => s + g.perMonth, 0)

  // Income is the whole bar unless spending is larger, in which case spending is.
  const whole = Math.max(income ?? 0, perMonth, 1)
  const short = left !== null && left < 0
  // One scale for every category bar, so a long bar means the same in both columns.
  const top = Math.max(...main.flatMap((g) => g.categories.map((c) => c.perMonth)), 1)

  const segments = [
    ...main.map((g) => ({ key: g.key, label: g.label, value: g.perMonth })),
    ...(restTotal > 0 ? [{ key: "debt" as const, label: "Everything else", value: restTotal }] : []),
  ]

  return (
    <ChartFrame
      title="Needs and wants"
      subtitle={
        months > 0
          ? `An average month, over ${months} complete month${months === 1 ? "" : "s"}.`
          : "No month is fully covered yet."
      }
      tableHead={["Category", "Kind", "Per month", "Share of spending"]}
      tableRows={groups.flatMap((g) =>
        g.categories.map((c) => [
          c.category,
          g.label,
          money(c.perMonth),
          percent(perMonth ? (c.perMonth / perMonth) * 100 : 0, 1),
        ]),
      )}
    >
      <div
        className="flex h-3 overflow-hidden rounded-full bg-[var(--color-plane)]"
        role="img"
        aria-label={[
          ...segments.map((s) => `${s.label} ${money(s.value)}`),
          left !== null ? (short ? `${money(-left)} more than income` : `${money(left)} left over`) : "",
        ]
          .filter(Boolean)
          .join(", ")}
      >
        {segments.map(
          (s) =>
            s.value > 0 && (
              <div
                key={s.label}
                className="h-full border-r-2 border-[var(--color-surface)] last:border-r-0"
                style={{ width: `${(s.value / whole) * 100}%`, background: COLOR[s.key] }}
              />
            ),
        )}
      </div>

      <dl className="mt-4 grid grid-cols-2 gap-x-4 gap-y-4 sm:grid-cols-4">
        {main.map((g) => (
          <Figure
            key={g.key}
            color={COLOR[g.key]}
            label={g.label}
            value={money(g.perMonth)}
            sub={of(g.perMonth, g.ofIncome, g.share)}
          />
        ))}
        {restTotal > 0 && (
          <Figure
            color={COLOR.debt}
            label="Everything else"
            value={money(restTotal)}
            sub={of(
              restTotal,
              income ? (restTotal / income) * 100 : null,
              perMonth ? (restTotal / perMonth) * 100 : 0,
            )}
          />
        )}
        {left !== null && (
          <Figure
            label={short ? "Over income" : "Left over"}
            value={money(Math.abs(left))}
            sub={
              short
                ? "Spent beyond what came in."
                : `${percent(income ? (left / income) * 100 : 0, 0)} of income.`
            }
          />
        )}
      </dl>

      {income === null && (
        <p className="mt-3 text-xs text-[var(--color-ink-muted)]">
          No income was identified in these statements, so the shares are of spending and
          nothing is shown as left over.
        </p>
      )}

      <div className="mt-6 grid gap-x-8 gap-y-6 border-t border-[var(--color-hairline)] pt-5 md:grid-cols-2">
        {main.map((g) => (
          <Group key={g.key} group={g} top={top} />
        ))}
      </div>

      {rest.length > 0 && (
        <div className="mt-6 border-t border-[var(--color-hairline)] pt-4">
          <h3 className="text-xs font-medium text-[var(--color-ink-secondary)]">
            Neither a need nor a want
          </h3>
          <ul className="mt-2 space-y-2.5">
            {rest.map((g) => (
              <li key={g.key} className="flex items-baseline justify-between gap-3">
                <span className="min-w-0">
                  <span className="block text-sm">{g.label}</span>
                  <span className="block text-xs leading-relaxed text-[var(--color-ink-muted)]">
                    {ABOUT[g.key]}{" "}
                    {g.categories.map((c, i) => (
                      <span key={c.category}>
                        {i > 0 && ", "}
                        <CategoryLink category={c.category} />
                      </span>
                    ))}
                  </span>
                </span>
                <span className="tnum shrink-0 text-sm font-medium">{money(g.perMonth)}</span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </ChartFrame>
  )
}

/** "46% of income" when income is known, otherwise the share of spending. */
function of(amount: number, ofIncome: number | null, share: number): string {
  if (amount <= 0) return "Nothing in an average month."
  return ofIncome !== null
    ? `${percent(ofIncome, 0)} of income.`
    : `${percent(share, 0)} of spending.`
}

function Figure({
  color,
  label,
  value,
  sub,
}: {
  color?: string
  label: string
  value: string
  sub: string
}) {
  return (
    <div className="min-w-0">
      <dt className="flex items-center gap-1.5 text-xs font-medium text-[var(--color-ink-muted)]">
        {color && (
          <span
            aria-hidden
            className="size-2.5 shrink-0 rounded-[2px]"
            style={{ background: color }}
          />
        )}
        <span className="truncate">{label}</span>
      </dt>
      <dd className="tnum mt-1 text-[1.75rem] leading-none font-light tracking-[-0.02em]">
        {value}
      </dd>
      <dd className="mt-1 text-xs text-[var(--color-ink-muted)]">{sub}</dd>
    </div>
  )
}

function CategoryLink({ category }: { category: string }) {
  return (
    <Link
      to={`/transactions?category=${encodeURIComponent(category)}&spend=1`}
      className="underline decoration-[var(--color-baseline)] underline-offset-2 hover:text-[var(--color-ink)]"
    >
      {category}
    </Link>
  )
}

/** One column: the group's name, then each of its categories, largest first. */
function Group({ group, top }: { group: SpendGroup; top: number }) {
  return (
    <section aria-label={group.label}>
      <div className="flex items-center gap-2">
        <h3 className="text-sm font-semibold">{group.label}</h3>
        <Hint label={ABOUT[group.key]}>
          <button
            type="button"
            aria-label={`About ${group.label.toLowerCase()}`}
            className="grid size-4 place-items-center rounded-full bg-[var(--color-plane)] text-[10px] leading-none text-[var(--color-ink-muted)]"
          >
            ?
          </button>
        </Hint>
        <span className="tnum ml-auto text-sm font-medium">{money(group.perMonth)}</span>
      </div>

      {group.categories.length === 0 ? (
        <p className="mt-2.5 text-xs text-[var(--color-ink-muted)]">
          Nothing in these statements falls here.
        </p>
      ) : (
        <ul className="mt-2.5 space-y-2.5">
          {group.categories.map((c) => (
            <li key={c.category}>
              <div className="flex items-baseline justify-between gap-3 text-sm">
                <Link
                  to={`/transactions?category=${encodeURIComponent(c.category)}&spend=1`}
                  className="truncate hover:underline"
                >
                  {c.category}
                </Link>
                <span className="tnum shrink-0">{money(c.perMonth)}</span>
              </div>
              <div
                className="mt-1 h-1.5 overflow-hidden rounded-full bg-[var(--color-plane)]"
                role="img"
                aria-label={`${c.category}: ${money(c.perMonth)} a month, ${percent(c.share, 0)} of ${group.label.toLowerCase()}`}
              >
                <div
                  className="h-full rounded-full"
                  style={{
                    width: `${Math.max((c.perMonth / top) * 100, 1.5)}%`,
                    background: COLOR[group.key],
                  }}
                />
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

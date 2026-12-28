import { schedule } from "@ember/runloop";
import { trustHTML } from "@ember/template";
import ConfirmSession from "discourse/components/dialog-messages/confirm-session";
import { ajax } from "discourse/lib/ajax";
import { escapeExpression } from "discourse/lib/utilities";
import User from "discourse/models/user";
import I18n, { i18n } from "discourse-i18n";

const DATE_ONLY = /^\d{4}-\d{2}-\d{2}$/;

export function t(key, options) {
  return i18n(`discourse_apim.${key}`, options);
}

const join = (kind, parts) => {
  const [start = "", ...rest] = parts.filter(Boolean);
  return rest.reduce(
    (first, second) => t(`joining.${kind}`, { first, second }),
    start
  );
};

// Put translated pieces together in whatever way suits the language, without any empty ones
export const joinSentences = (...parts) => join("sentences", parts);
export const joinList = (...parts) => join("list", parts);

export function formatNumber(value) {
  return new Intl.NumberFormat(I18n.currentBcp47Locale).format(value ?? 0);
}

export function formatDate(value, { month = "long", year } = {}) {
  return new Intl.DateTimeFormat(I18n.currentBcp47Locale, {
    day: "numeric",
    month,
    year,
    // Usage is counted in UTC days, so don't shift them into another timezone
    timeZone: DATE_ONLY.test(value) ? "UTC" : undefined,
  }).format(new Date(value));
}

// For the first day of a month, which is in UTC
export function formatMonth(value, { year } = {}) {
  return new Intl.DateTimeFormat(I18n.currentBcp47Locale, {
    month: "long",
    year,
    timeZone: "UTC",
  }).format(new Date(value));
}

// Such as 15-19 February 2026. Takes dates without a time.
export function formatDates(from, to) {
  return new Intl.DateTimeFormat(I18n.currentBcp47Locale, {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  }).formatRange(new Date(from), new Date(to));
}

// Easier to follow than milliseconds, if you don't work with them every day
export function formatSeconds(milliseconds) {
  const seconds = Math.max(Math.round(milliseconds / 10) / 100, 0.01);
  return t("seconds", { count: seconds, number: formatNumber(seconds) });
}

// Long email addresses are easiest to read if they wrap after the "@"
export function wrapAddress(text) {
  return trustHTML(escapeExpression(text).replaceAll("@", "@<wbr>"));
}

// Days of the week are easier to place than dates, but only for the last few
function formatRecent(value) {
  if (moment().diff(value, "days") >= 6) {
    return formatDate(value);
  }

  return new Intl.DateTimeFormat(I18n.currentBcp47Locale, {
    weekday: "long",
    hour: "numeric",
    minute: "2-digit",
  }).format(new Date(value));
}

// A date isn't enough for limits that reset every day, or for the last day of any other
export function formatReset({ ends_at, resets_often, enforced }) {
  const today = enforced && moment(ends_at).diff(moment(), "hours") < 24;
  return resets_often || today ? formatRecent(ends_at) : formatDate(ends_at);
}

// Why a key has the status it does. The scope chooses who it's worded for.
export function explainStatus(scope, { status, allowance, problem }) {
  const time = problem?.since ?? problem?.until;

  return t(`${scope}.${status}${problem?.until ? "_before" : ""}`, {
    date: allowance && formatReset(allowance),
    limit: allowance && formatNumber(allowance.limit),
    percent: problem?.percent ?? allowance?.percent,
    calls: formatNumber(problem?.calls),
    time: time && formatRecent(time),
  });
}

// For customers, when it's the API that's at fault
export function explainApiProblem(problem) {
  const { api, kind, from, average_ms, usual_ms, failed_share, to_blame } =
    problem;

  if (kind === "slow") {
    return t("api_problem.slow", {
      api,
      date: formatDate(from),
      average: formatSeconds(average_ms),
      usual: formatSeconds(usual_ms),
    });
  }

  const today = from === moment.utc().format("YYYY-MM-DD");
  return joinSentences(
    t(`api_problem.failing${today ? "_today" : ""}`, {
      api,
      date: formatDate(from),
      percent: percentOf(failed_share, 1),
    }),
    t(`api_problem.${to_blame ? "yours" : "maybe_yours"}`)
  );
}

// For a key that was posted here and hasn't been replaced since
export function explainLeak(scope, { leaked }) {
  return leaked
    ? t(`${scope}.leaked${leaked.seen ? "_seen" : ""}`, {
        date: formatDate(leaked.at),
      })
    : null;
}

export function ago(value) {
  return moment(value).fromNow();
}

// For staff. Keys can be older than Azure's figures, so "never" isn't always true.
export function describeLastCall({ last_called_at, known_from }) {
  if (last_called_at) {
    return ago(last_called_at);
  }

  return known_from
    ? t("dashboard.not_since", {
        date: formatDate(known_from, { month: "short", year: "numeric" }),
      })
    : t("dashboard.details.never");
}

// Says "<1" rather than 0 when there are some
export function percentOf(part, whole) {
  if (!whole || !part) {
    return "0";
  }

  const percent = Math.round((part * 100) / whole);
  return percent === 0 ? "<1" : formatNumber(percent);
}

// Never says 100 if there were any failures
export function percentWorked(failed, calls) {
  return formatNumber(Math.floor(((calls - failed) * 10000) / calls) / 100);
}

// The dashboard's table has shorter wording than elsewhere
export function describeChange(now, before, wording = "usage") {
  // Azure's figures don't go back that far
  if (before === null) {
    return null;
  }

  if (!before) {
    return now ? t(`${wording}.none_before`) : null;
  }

  const percent = Math.round(((now - before) * 100) / before);

  if (percent === 0) {
    return t(`${wording}.same`);
  }

  return t(percent > 0 ? `${wording}.up` : `${wording}.down`, {
    percent: formatNumber(Math.abs(percent)),
  });
}

export function sumDays(days) {
  return days.reduce(
    (sum, day) => ({
      calls: sum.calls + day.success + day.rejected,
      rejected: sum.rejected + day.rejected,
    }),
    { calls: 0, rejected: 0 }
  );
}

// People using a keyboard or screen reader lose their place when what they've just used is
// removed or disabled, so this says where to go next. Takes a selector, or a function if it
// depends on what's there by then.
export function focusAfterRender(target, { onlyIfLost = false } = {}) {
  schedule("afterRender", () => {
    if (!onlyIfLost || document.activeElement === document.body) {
      const element =
        typeof target === "function"
          ? target()
          : document.querySelector(target);
      element?.focus();
    }
  });
}

// For forms that write to lots of people. Browsers take it to mean that the form's finished.
export function ignoreEnter(event) {
  if (event.key === "Enter") {
    event.preventDefault();
  }
}

// What a customer has agreed to, which is the same as everyone else on their plan unless
// your team has said otherwise
export function agreedWith({ arrangement, plan_agreed }) {
  return arrangement ?? plan_agreed ?? "unknown";
}

// What it means not to have chosen one
export function describeUnset(planAgreed) {
  return planAgreed
    ? t("agreed.from_plan", { agreed: t(`agreed.${planAgreed}`) })
    : t("agreed.unknown");
}

// Whether your team still has to do something before a customer can see their key here
export function needsOwner(key) {
  return (
    (!key.owner || key.owner.only_team) &&
    !key.invited &&
    key.status !== "suspended" &&
    agreedWith(key) !== "ours"
  );
}

// Somebody your team has asked to join, so that they can have a key
export function describeInvited({ email, at }) {
  return t("owner_invite.invited", { email, date: formatDate(at) });
}

// For staff, under a customer's name. If that's a person, what your team called their key in
// Azure often says where they're from.
export function whoAndWhat({ customer, organisation, name_from_team, name }) {
  const who = organisation ?? name_from_team;
  return who && who !== customer ? joinList(who, name) : name;
}

export function mailtoLink(email, { title, body } = {}) {
  const address = `mailto:${encodeURIComponent(email).replace("%40", "@")}`;

  if (!title) {
    return address;
  }

  // Some email programs ignore line breaks without both of these characters
  const text = encodeURIComponent(body.replaceAll("\n", "\r\n"));
  return `${address}?subject=${encodeURIComponent(title)}&body=${text}`;
}

// Makes a request that hands out or changes a key. The server might first want
// people to confirm it's them. Returns null if they'd rather not, and an empty object if it's
// done but there's nothing to show.
export async function confirmedRequest(dialog, path, type, data) {
  const result = await ajax(path, { type, data });

  if (!result?.confirm_session) {
    return result ?? {};
  }

  // The ways this person can do that. Before 2026.12, Discourse doesn't say.
  const { methods } = await User.current().trustedSession();

  if (methods && !Object.values(methods).flat().some(Boolean)) {
    await dialog.alert(i18n("user.confirm_access.external_login_required"));
    return null;
  }

  return new Promise((resolve, reject) => {
    dialog.dialog({
      title: i18n("user.confirm_access.title"),
      type: "notice",
      bodyComponent: ConfirmSession,
      bodyComponentModel: { methods },
      didConfirm: () =>
        confirmedRequest(dialog, path, type, data).then(resolve, reject),
      didCancel: () => resolve(null),
    });
  });
}

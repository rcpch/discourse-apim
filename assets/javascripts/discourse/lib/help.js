import { formatDate, formatNumber, t } from "./apim.js";

const MOST_PROBLEMS = 5;

const list = (title, items) =>
  items.length
    ? [`**${title}**`, "", ...items.map((item) => `* ${item}`), ""]
    : [];

// The team might be somewhere else, so say which timezone it is
function formatTime(value) {
  const time = new Date(value).toISOString().slice(11, 16);
  return `${formatDate(value.slice(0, 10), { year: "numeric" })}, ${time} UTC`;
}

function describeProblem({ title, code, endpoint, api, calls }) {
  return t("help.problem", {
    title: code ? `${code} ${title}` : title,
    endpoint: endpoint ? `\`${endpoint}\`` : api,
    calls: t("problems.calls", { count: calls, number: formatNumber(calls) }),
  });
}

// What the team will want to know about a key, which people can change before they send it
export function describeKey(apiKey, { owner, usageKnown }) {
  const { last_called_at, problems = [] } = apiKey;
  const facts = [
    t("help.plan", { name: apiKey.name }),
    t("key.reference", { reference: apiKey.reference }),
    owner.is_group && t("help.group", { name: owner.title }),
    t("help.status", { status: t(`status.${apiKey.status}`) }),
    usageKnown &&
      t("help.calls", {
        calls: formatNumber(apiKey.calls),
        rejected: formatNumber(apiKey.rejected),
      }),
    last_called_at && t("help.last_call", { time: formatTime(last_called_at) }),
  ].filter(Boolean);

  return [
    ...list(t("help.about"), facts),
    ...list(
      t("problems.title"),
      problems.slice(0, MOST_PROBLEMS).map(describeProblem)
    ),
    `**${t("help.question")}**`,
    "",
    "",
  ].join("\n");
}

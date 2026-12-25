import {
  agreedWith,
  describeChange,
  describeLastCall,
  formatDate,
  formatNumber,
  needsOwner,
  percentOf,
  t,
  whoAndWhat,
} from "../../lib/apim.js";
import ApimMeter from "./meter.gjs";
import ApimStatus from "./status.gjs";

const HIGH_REJECTED_SHARE = 0.2;

// Free is what most people would expect
const agreedTag = (key) =>
  ["paying", "ours"].includes(agreedWith(key))
    ? t(`agreed.${agreedWith(key)}`)
    : null;
const replaceTag = ({ notice }) =>
  notice?.kind === "replacement_due"
    ? t(`dashboard.${notice.overdue ? "not_replaced" : "replace_by"}`, {
        date: formatDate(notice.due_on),
      })
    : null;
const neededTag = ({ idle_check }) =>
  idle_check?.state === "overdue"
    ? t("dashboard.no_answer", { date: formatDate(idle_check.due_on) })
    : idle_check?.state === "waiting"
      ? t("dashboard.filters.asked_if_needed")
      : null;
const calls = (key) => t("dashboard.calls", { calls: formatNumber(key.calls) });
const change = (key) =>
  describeChange(key.calls, key.previous_calls, "dashboard");
const rejected = (key) =>
  key.calls ? `${percentOf(key.rejected, key.calls)}%` : "–";
const highRejected = (key) =>
  key.calls && key.rejected / key.calls >= HIGH_REJECTED_SHARE;
const limit = ({ allowance }) =>
  t(allowance.enforced ? "dashboard.limit_blocks" : "dashboard.limit_guide", {
    percent: formatNumber(allowance.percent),
    limit: formatNumber(allowance.limit),
  });

// One key in the dashboard's list
export default <template>
  <tr data-key-id={{@apiKey.id}}>
    <td class="--customer">
      <button
        class="apim-link"
        type="button"
        {{on "click" (fn @onOpen @apiKey)}}
      >
        {{~@apiKey.customer~}}
      </button>
      <span class="apim-table__about">
        {{whoAndWhat @apiKey}}
        {{#each
          (array (agreedTag @apiKey) (replaceTag @apiKey) (neededTag @apiKey))
          as |tag|
        }}
          {{#if tag}}
            <span class="apim-table__tag">{{tag}}</span>
          {{/if}}
        {{/each}}
        {{#if (needsOwner @apiKey)}}
          <span class="apim-table__tag">
            {{t "dashboard.filters.needs_owner"}}
          </span>
        {{else if @apiKey.invited}}
          <span class="apim-table__tag">{{t "dashboard.filters.invited"}}</span>
        {{/if}}
      </span>
      {{#if @apiKey.purpose}}
        <span class="apim-table__purpose">{{@apiKey.purpose}}</span>
      {{/if}}
    </td>
    <td class="--status"><ApimStatus @status={{@apiKey.status}} /></td>
    {{#if @usageKnown}}
      <td class="--calls">
        <span class="apim-table__wide">{{formatNumber @apiKey.calls}}</span>
        <span class="apim-table__narrow">{{calls @apiKey}}</span>
        <span class="apim-table__about">{{change @apiKey}}</span>
      </td>
      <td class="--rejected {{if (highRejected @apiKey) '--high'}}">
        {{~rejected @apiKey~}}
      </td>
      <td class="--limit">
        {{#if @apiKey.allowance}}
          <ApimMeter @allowance={{@apiKey.allowance}} @text={{limit @apiKey}} />
          <span class="apim-table__about">{{limit @apiKey}}</span>
        {{else}}
          <span class="apim-table__wide">–</span>
        {{/if}}
      </td>
      <td class="--last_call">{{describeLastCall @apiKey}}</td>
    {{/if}}
  </tr>
</template>

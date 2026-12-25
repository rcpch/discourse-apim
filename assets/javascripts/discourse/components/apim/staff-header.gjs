import DHorizontalOverflowNav from "discourse/ui-kit/d-horizontal-overflow-nav";
import DNavItem from "discourse/ui-kit/d-nav-item";
import { formatNumber, t } from "../../lib/apim.js";

const label = (tab, count) =>
  count
    ? t(`dashboard.tabs.${tab}_count`, { count: formatNumber(count) })
    : t(`dashboard.tabs.${tab}`);

// The top of each of your team's pages
export default <template>
  <header class="apim-staff-header">
    <div class="apim-staff-header__title">
      <h1 class="apim-staff-header__heading">{{t "dashboard.title"}}</h1>
      {{yield}}
    </div>
    <DHorizontalOverflowNav @ariaLabel={{t "dashboard.title"}}>
      <DNavItem @label="discourse_apim.dashboard.tabs.overview" @route="apim" />
      <DNavItem
        @i18nLabel={{label "contact" @toContact}}
        @route="apim-follow-up"
      />
      <DNavItem
        @label="discourse_apim.dashboard.tabs.health"
        @route="apim-customer-health"
      />
      <DNavItem
        @label="discourse_apim.dashboard.tabs.usage"
        @route="apim-usage"
      />
      <DNavItem
        @i18nLabel={{label "api_health" @apiProblems}}
        @route="apim-api-health"
      />
    </DHorizontalOverflowNav>
  </header>
</template>

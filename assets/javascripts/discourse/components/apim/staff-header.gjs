import DHorizontalOverflowNav from "discourse/ui-kit/d-horizontal-overflow-nav";
import DNavItem from "discourse/ui-kit/d-nav-item";
import { formatNumber, t } from "../../lib/apim.js";

const contactLabel = (count) =>
  count
    ? t("dashboard.tabs.contact_count", { count: formatNumber(count) })
    : t("dashboard.tabs.contact");

// The top of each of your team's pages
export default <template>
  <header class="apim-staff-header">
    <div class="apim-staff-header__title">
      <h1>{{t "dashboard.title"}}</h1>
      {{yield}}
    </div>
    <DHorizontalOverflowNav @ariaLabel={{t "dashboard.title"}}>
      <DNavItem @label="discourse_apim.dashboard.tabs.overview" @route="apim" />
      <DNavItem
        @i18nLabel={{contactLabel @toContact}}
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
    </DHorizontalOverflowNav>
  </header>
</template>

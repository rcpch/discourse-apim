import { registerReviewableTypeLabel } from "discourse/components/reviewable/item";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import ApimDeclinePlan from "../components/modal/apim-decline-plan.gjs";
import ReviewableApimPlanRequest from "../components/reviewable/apim-plan-request.gjs";
import { t } from "../lib/apim.js";

// Unlike the simpler way to add one, this highlights it on all of the pages it's for
const sidebarLink = (details) => (BaseLink) =>
  class extends BaseLink {
    name = details.name;
    route = details.routes[0];
    currentWhen = details.routes.join(" ");
    title = details.text;
    text = details.text;
    defaultPrefixValue = details.icon;
  };

export default {
  name: "apim",

  initialize() {
    withPluginApi((api) => {
      if (api.getCurrentUser()?.can_see_apim_dashboard) {
        api.addCommunitySectionLink(
          sidebarLink({
            name: "apim-dashboard",
            routes: [
              "apim",
              "apim-follow-up",
              "apim-customer-health",
              "apim-usage",
              "apim-api-health",
            ],
            text: t("dashboard.title"),
            icon: "gauge-high",
          })
        );
      }

      if (api.container.lookup("service:site").can_see_apim_reference) {
        api.addCommunitySectionLink(
          sidebarLink({
            name: "apim-reference",
            routes: [
              "apim-reference",
              "apim-reference-api",
              "apim-reference-endpoint",
            ],
            text: t("reference.title"),
            icon: "book",
          })
        );
      }

      api.registerReviewableComponent(
        "ReviewableApimPlanRequest",
        () => ReviewableApimPlanRequest
      );
      api.registerReviewableActionModal("decline_apim_plan", ApimDeclinePlan);
      // Otherwise it would say that it had been flagged, and answers would be about a post
      registerReviewableTypeLabel(
        "ReviewableApimPlanRequest",
        "review.types.reviewable_apim_plan_request.title"
      );
      api.registerReviewableStatusName(
        "ReviewableApimPlanRequest",
        "approved",
        "rejected"
      );

      api.registerNotificationTypeRenderer(
        "discourse_apim_alert",
        (NotificationTypeBase) =>
          class extends NotificationTypeBase {
            // These are about someone else's key, or an API
            get forTeam() {
              return this.notification.data.kind.startsWith("team.");
            }

            get aboutApi() {
              return this.notification.data.kind.startsWith("team.api_");
            }

            // Your team has just given them one
            get given() {
              return this.notification.data.kind === "given";
            }

            get icon() {
              return (this.forTeam || this.given) && !this.aboutApi
                ? "key"
                : "triangle-exclamation";
            }

            get linkTitle() {
              if (this.given) {
                return t("notifications.given_title");
              }
              if (this.aboutApi) {
                return t("notifications.team.api_title");
              }

              return t(`notifications.${this.forTeam ? "team." : ""}title`);
            }

            get label() {
              const {
                api: apiName,
                customer,
                key_name,
              } = this.notification.data;
              return this.forTeam ? (customer ?? apiName) : key_name;
            }

            get description() {
              const { data } = this.notification;
              return t(`notifications.${data.kind}`, data);
            }

            get linkHref() {
              return getURL(this.notification.data.path);
            }
          }
      );
    });
  },
};

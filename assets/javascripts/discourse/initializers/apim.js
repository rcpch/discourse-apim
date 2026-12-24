import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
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

      api.registerNotificationTypeRenderer(
        "discourse_apim_alert",
        (NotificationTypeBase) =>
          class extends NotificationTypeBase {
            // These are about someone else's key
            get forTeam() {
              return this.notification.data.kind.startsWith("team.");
            }

            // Your team has just given them one
            get given() {
              return this.notification.data.kind === "given";
            }

            get icon() {
              return this.forTeam || this.given
                ? "key"
                : "triangle-exclamation";
            }

            get linkTitle() {
              if (this.given) {
                return t("notifications.given_title");
              }

              return t(`notifications.${this.forTeam ? "team." : ""}title`);
            }

            get label() {
              const { customer, key_name } = this.notification.data;
              return this.forTeam ? customer : key_name;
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

import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { t } from "../lib/apim.js";

export default {
  name: "apim",

  initialize() {
    withPluginApi((api) => {
      if (api.getCurrentUser()?.can_see_apim_dashboard) {
        api.addCommunitySectionLink({
          name: "apim-dashboard",
          route: "apim",
          title: t("dashboard.title"),
          text: t("dashboard.title"),
          icon: "gauge-high",
        });
      }

      if (api.container.lookup("service:site").can_see_apim_reference) {
        api.addCommunitySectionLink({
          name: "apim-reference",
          route: "apim-reference",
          title: t("reference.title"),
          text: t("reference.title"),
          icon: "book",
        });
      }

      api.registerNotificationTypeRenderer(
        "discourse_apim_alert",
        (NotificationTypeBase) =>
          class extends NotificationTypeBase {
            // These are about someone else's key
            get forTeam() {
              return this.notification.data.kind.startsWith("team.");
            }

            get icon() {
              return this.forTeam ? "key" : "triangle-exclamation";
            }

            get linkTitle() {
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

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
            icon = "triangle-exclamation";
            linkTitle = t("notifications.title");

            get label() {
              return this.notification.data.key_name;
            }

            get description() {
              return t(`notifications.${this.notification.data.kind}`);
            }

            get linkHref() {
              return getURL(this.notification.data.path);
            }
          }
      );
    });
  },
};

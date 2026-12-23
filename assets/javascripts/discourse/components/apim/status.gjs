import dIcon from "discourse/ui-kit/helpers/d-icon";
import { t } from "../../lib/apim.js";

const ICONS = {
  working: "circle-check",
  over_guide: "circle-check",
  limit_reached: "circle-xmark",
  near_limit: "triangle-exclamation",
  failing: "triangle-exclamation",
  gone_quiet: "triangle-exclamation",
  idle: "moon",
  never_used: "circle-minus",
  suspended: "circle-pause",
  unknown: "circle-question",
};

const iconFor = (status) => ICONS[status];
const labelFor = (status) => t(`status.${status}`);

export default <template>
  <span class="apim-status --{{@status}}" ...attributes>
    {{dIcon (iconFor @status)}}
    <span>{{labelFor @status}}</span>
  </span>
</template>

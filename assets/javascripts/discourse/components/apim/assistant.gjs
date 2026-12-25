import DCopyButton from "discourse/ui-kit/d-copy-button";
import { t } from "../../lib/apim.js";

const GUIDE =
  "https://meta.discourse.org/t/connecting-your-apps-to-discourse-mcp-server/411637";

const title = (topic) => t(`assistant.${topic}.title`);
const about = (topic) => t(`assistant.${topic}.about`);

// How someone can have their AI assistant look up what's on this page
export default <template>
  <details class="apim-more apim-assistant">
    <summary class="apim-more__summary">{{title @topic}}</summary>
    <p>{{about @topic}}</p>
    {{yield}}
    <p>{{t "assistant.connect"}}</p>
    <p class="apim-assistant__address">
      <code>{{@address}}</code>
      <DCopyButton
        @copyClass="btn-default"
        @translatedLabel={{t "reference.copy_address"}}
        @translatedLabelAfterCopy={{t "key.copied"}}
        @value={{@address}}
      />
    </p>
    <p>
      <a href={{GUIDE}} rel="noopener noreferrer" target="_blank">{{t
          "assistant.steps"
        }}</a>
    </p>
  </details>
</template>

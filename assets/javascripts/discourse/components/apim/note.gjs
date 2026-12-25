import getURL from "discourse/lib/get-url";
import { ago, formatDate, t } from "../../lib/apim.js";

const about = ({ username, created_at, is_message }) =>
  username
    ? t(`notes.${is_message ? "message_by" : "by"}`, {
        username,
        ago: ago(created_at),
      })
    : ago(created_at);

const hidden = ({ hide_until }) =>
  t("notes.hidden", { date: formatDate(hide_until, { year: "numeric" }) });

// Something your team wrote about a customer, or a message that they sent them
export default <template>
  <div class="apim-staff-note" ...attributes>
    {{#if @note.path}}
      <p><a href={{getURL @note.path}}>{{@note.text}}</a></p>
    {{else if @note.text}}
      <p class="apim-staff-note__text">{{@note.text}}</p>
    {{/if}}
    <p class="apim-note">
      {{about @note}}
      {{#if (and @note.hide_until (not @withoutDate))}}{{hidden @note}}{{/if}}
    </p>
  </div>
</template>

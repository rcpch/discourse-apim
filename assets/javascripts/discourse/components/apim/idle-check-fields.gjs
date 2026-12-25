import { joinSentences, t } from "../../lib/apim.js";

const DATE = "YYYY-MM-DD";

const tomorrow = () => moment().add(1, "day").format(DATE);

// What the form starts with
export const newIdleCheck = () => ({
  due_on: moment().add(4, "weeks").format(DATE),
  message: "",
});

// What your team can choose when it asks customers if they still need their keys
export default <template>
  <p>{{joinSentences @to (t "idle_check.about")}}</p>
  {{#let (tomorrow) as |earliest|}}
    <@form.Field
      @name="due_on"
      @title={{t "key_control.due_on"}}
      @type="input-date"
      @validation="required|dateAfterOrEqual:{{earliest}}"
      as |field|
    >
      <field.Control min={{earliest}} />
    </@form.Field>
  {{/let}}
  <@form.Field
    @description={{t "idle_check.message_about"}}
    @format="full"
    @name="message"
    @title={{t "idle_check.message"}}
    @type="textarea"
    @validation="length:0,1000"
    as |field|
  >
    <field.Control @height={{90}} />
  </@form.Field>
</template>

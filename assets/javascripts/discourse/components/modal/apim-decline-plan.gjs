import Component from "@glimmer/component";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { t } from "../../lib/apim.js";

// Asks your team why a key can't move to the plan its customer asked for, so that we can tell them
export default class ApimDeclinePlan extends Component {
  formData = { reason: "" };

  get about() {
    const { created_by } = this.args.model.reviewable;
    return t("plan_request.decline.reason_about", {
      username: created_by.username,
    });
  }

  @action
  async submit(data) {
    const { action: decline, performConfirmed } = this.args.model;
    await performConfirmed(decline, data);
    this.args.closeModal();
  }

  <template>
    <DModal
      class="apim-decline-plan-modal"
      @closeModal={{@closeModal}}
      @title={{t "plan_request.decline.title"}}
    >
      <:body>
        <Form @data={{this.formData}} @onSubmit={{this.submit}} as |form|>
          <form.Field
            @description={{this.about}}
            @format="full"
            @name="reason"
            @title={{t "plan_request.decline.reason"}}
            @type="textarea"
            @validation="required:trim|length:1,2000"
            as |field|
          >
            <field.Control @height={{120}} />
          </form.Field>
          <form.Actions>
            <form.Submit @label="discourse_apim.plan_request.decline.submit" />
            <DModalCancel @close={{@closeModal}} />
          </form.Actions>
        </Form>
      </:body>
    </DModal>
  </template>
}

import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { formatNumber, t } from "../../lib/apim.js";
import ApimAgreedSelect from "../apim/agreed-select.gjs";

export default class ApimPlan extends Component {
  @tracked saving = false;
  @tracked flash = null;
  @tracked form = null;

  draft = {
    guide_calls_per_month: this.args.model.plan.guide_calls_per_month ?? null,
    arrangement: this.args.model.plan.arrangement ?? null,
    hidden: Boolean(this.args.model.plan.hidden),
    requestable: Boolean(this.args.model.plan.requestable),
  };

  get title() {
    return t("dashboard.plans.modal_title", {
      name: this.args.model.plan.name,
    });
  }

  get enforcedNote() {
    const { quota_calls, quota_tracked } = this.args.model.plan;
    return (
      quota_tracked &&
      t("dashboard.plans.guide_enforced", { limit: formatNumber(quota_calls) })
    );
  }

  // Nobody asks people to pay for a plan they can join by themselves
  get unset() {
    const { self_service, published } = this.args.model.plan;
    return t(
      self_service && published ? "agreed.free_for_all" : "agreed.unknown"
    );
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  async save({ guide_calls_per_month, ...choices }) {
    this.saving = true;

    try {
      const data = await ajax(
        `/apim/dashboard/plans/${this.args.model.plan.id}.json`,
        {
          type: "PUT",
          data: {
            ...choices,
            ...(!this.enforcedNote && { guide_calls_per_month }),
          },
        }
      );
      this.args.model.onUpdate(data);
      this.args.closeModal();
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DModal
      class="apim-plan-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType="error"
      @title={{this.title}}
    >
      <:body>
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.save}}
          as |form data|
        >
          {{#if this.enforcedNote}}
            <p>{{this.enforcedNote}}</p>
          {{else}}
            <form.Field
              @description={{t "dashboard.plans.guide_about"}}
              @format="full"
              @name="guide_calls_per_month"
              @title={{t "dashboard.plans.guide_label"}}
              @type="input-number"
              @validation="integer|between:1"
              as |field|
            >
              <field.Control min="1" />
            </form.Field>
          {{/if}}
          <form.Field
            @description={{t "agreed.plan_about"}}
            @format="full"
            @name="arrangement"
            @showOptional={{false}}
            @title={{t "agreed.label"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <ApimAgreedSelect
                aria-describedby={{field.describedBy}}
                id={{field.id}}
                @onChange={{field.set}}
                @unset={{this.unset}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
          <form.Field
            @format="full"
            @name="hidden"
            @title={{t "dashboard.plans.hide"}}
            @type="checkbox"
            as |field|
          >
            <field.Control />
          </form.Field>
          {{! Nobody can move to a plan that isn't on offer }}
          {{#if (and @model.plan.published (not data.hidden))}}
            <form.Field
              @format="full"
              @name="requestable"
              @title={{t "dashboard.plans.requestable"}}
              @type="checkbox"
              as |field|
            >
              <field.Control>
                {{t "dashboard.plans.requestable_about"}}
              </field.Control>
            </form.Field>
          {{/if}}
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.form.submit}}
          @isLoading={{this.saving}}
          @label="discourse_apim.dashboard.plans.save"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}

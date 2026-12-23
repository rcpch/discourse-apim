import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { formatNumber, t } from "../../lib/apim.js";

export default class ApimPlan extends Component {
  @tracked guide = this.args.model.plan.guide_calls_per_month ?? "";
  @tracked hidden = Boolean(this.args.model.plan.hidden);
  @tracked saving = false;
  @tracked flash = null;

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

  @action
  typeGuide(event) {
    this.guide = event.target.value;
  }

  @action
  toggleHidden(event) {
    this.hidden = event.target.checked;
  }

  @action
  async save(event) {
    event?.preventDefault();
    this.saving = true;

    try {
      const data = await ajax(
        `/apim/dashboard/plans/${this.args.model.plan.id}.json`,
        {
          type: "PUT",
          data: {
            hidden: this.hidden,
            ...(!this.enforcedNote && { guide_calls_per_month: this.guide }),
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
        <form class="apim-page" {{on "submit" this.save}}>
          {{#if this.enforcedNote}}
            <p>{{this.enforcedNote}}</p>
          {{else}}
            <div>
              <label for="apim-plan-guide">
                {{t "dashboard.plans.guide_label"}}
              </label>
              <input
                aria-describedby="apim-plan-guide-about"
                id="apim-plan-guide"
                min="1"
                type="number"
                value={{this.guide}}
                {{on "input" this.typeGuide}}
              />
              <p class="apim-note" id="apim-plan-guide-about">
                {{t "dashboard.plans.guide_about"}}
              </p>
            </div>
          {{/if}}
          <label class="checkbox-label">
            <input
              checked={{this.hidden}}
              type="checkbox"
              {{on "change" this.toggleHidden}}
            />
            {{t "dashboard.plans.hide"}}
          </label>
        </form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.save}}
          @isLoading={{this.saving}}
          @label="discourse_apim.dashboard.plans.save"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}

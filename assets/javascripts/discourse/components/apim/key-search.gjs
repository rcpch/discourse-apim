import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import { formatNumber, t } from "../../lib/apim.js";

const CHANNEL = "/apim/keys-checked";

// Says whose key it is, and whether it still works. If we don't recognise it, every key has to be
// read again from Azure before we can say that it isn't anybody's.
export default class ApimKeySearch extends Component {
  @service a11y;
  @service messageBus;

  @tracked message = t("key_search.looking");

  constructor() {
    super(...arguments);
    this.search();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.#stopWaiting();
  }

  async search() {
    try {
      const result = await ajax("/apim/dashboard/key-searches.json", {
        type: "POST",
        data: { password: this.args.apiKey },
      });

      if (!this.isDestroying) {
        this.#show(result);
      }
    } catch (error) {
      if (!this.isDestroying) {
        this.#say(extractError(error));
      }
    }
  }

  @action
  finishChecking({ worked }) {
    this.#stopWaiting();

    if (worked) {
      this.search();
    } else {
      this.#say(t("key_search.failed"));
    }
  }

  #show({ status, customer, key_id, message_bus_last_id }) {
    if (status === "checking") {
      this.messageBus.subscribe(
        CHANNEL,
        this.finishChecking,
        message_bus_last_id
      );
    }

    const count = this.args.keyCount;
    this.#say(
      t(`key_search.${status}`, {
        customer,
        count,
        number: formatNumber(count),
      })
    );
    this.args.onFind(key_id);
  }

  #say(message) {
    this.message = message;
    this.a11y.announce(message);
  }

  #stopWaiting() {
    this.messageBus.unsubscribe(CHANNEL, this.finishChecking);
  }

  <template>
    <p class="apim-key-search">{{this.message}}</p>
  </template>
}

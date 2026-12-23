import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { t } from "../../lib/apim.js";

export default class ApimGroupNav extends Component {
  static shouldRender({ group }) {
    return group.show_apim_keys;
  }

  // .gjs connectors don't get the outlet's <li>
  <template>
    <li class="group-nav__apim">
      <LinkTo @route="group.apim">
        {{dIcon "key"}}
        {{t "title"}}
      </LinkTo>
    </li>
  </template>
}

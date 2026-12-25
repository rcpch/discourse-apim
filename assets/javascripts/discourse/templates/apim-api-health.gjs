import ApimApiHealth from "../components/apim/api-health.gjs";

export default <template>
  <ApimApiHealth @data={{@controller.model}} />
</template>

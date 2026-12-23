import ApimReferenceList from "../components/apim/reference-list.gjs";

export default <template>
  <ApimReferenceList @apis={{@controller.model.apis}} />
</template>

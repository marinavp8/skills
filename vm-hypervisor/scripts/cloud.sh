# Se carga desde vm.sh: sustituye al hipervisor por Terraform cuando se usa --cloud.
tf() { TF_PLUGIN_CACHE_DIR="$ROOT/tf-plugins" TF_IN_AUTOMATION=1 terraform -chdir="$STATE/terraform" "$@"; }

cloud_sesion() { # solo lectura; no imprime credenciales
  case $CLOUD in
    aws) command -v aws >/dev/null || die "falta la CLI aws"
         aws sts get-caller-identity ${PERFIL:+--profile "$PERFIL"} >/dev/null || die "sin sesión en AWS: ! aws sso login" ;;
    azure) command -v az >/dev/null || die "falta la CLI az"
         az account show --subscription "$SUSCRIPCION" >/dev/null || die "sin sesión en Azure: ! az login" ;;
    gcp) command -v gcloud >/dev/null || die "falta la CLI gcloud"
         gcloud auth application-default print-access-token >/dev/null || die "sin credenciales para Terraform: ! gcloud auth application-default login" ;;
  esac
}

cloud_preparar() {
  command -v terraform >/dev/null || die "falta terraform"
  mkdir -p "$STATE/terraform" "$ROOT/tf-plugins"
  cp "$SKILL/terraform/$CLOUD"/*.tf "$SKILL/terraform/$CLOUD/.gitignore" "$STATE/terraform/"
  {
    printf 'name = "%s"\nssh_cidr = "%s"\nssh_public_key_path = "%s"\ndisk_gb = %s\n' "$NAME" "$SSHCIDR" "$STATE/id_ed25519.pub" "$DISK"
    [ -z "$REGION" ] || printf 'region = "%s"\n' "$REGION"
    [ -z "$TIPO" ] || printf 'instance_type = "%s"\n' "$TIPO"
    case $CLOUD in
      aws) [ -z "$PERFIL" ] || printf 'profile = "%s"\n' "$PERFIL" ;;
      azure) printf 'subscription_id = "%s"\n' "$SUSCRIPCION" ;;
      gcp) printf 'project = "%s"\n' "$PROYECTO"; [ -z "$ZONA" ] || printf 'zone = "%s"\n' "$ZONA" ;;
    esac
  } > "$STATE/terraform/terraform.tfvars"
}

cloud_comprobar() {
  cloud_sesion
  cloud_preparar
  tf init -input=false >/dev/null || die "terraform init ha fallado"
  tf validate >/dev/null || die "terraform validate ha fallado"
  tf plan -input=false -out=tfplan || die "terraform plan ha fallado"
}

cloud_crear() { tf apply -input=false tfplan; }

cloud_borrar() {
  cloud_sesion
  local spot=""
  # Del estado y no de los outputs: así también cubre una creación a medias.
  [ "$CLOUD" != aws ] || spot=$(tf state show -no-color aws_instance.vm 2>/dev/null | sed -n 's/.*spot_instance_request_id *= *"\(sir-[a-z0-9]*\)".*/\1/p' || true)
  tf destroy -input=false -auto-approve || die "terraform destroy ha fallado; se conserva $STATE"
  case $spot in
    sir-*) aws ec2 cancel-spot-instance-requests --spot-instance-request-ids "$spot" --region "${REGION:-eu-west-1}" ${PERFIL:+--profile "$PERFIL"} >/dev/null \
             || die "no se pudo cancelar la solicitud spot $spot: cancélala a mano" ;;
  esac
}

cloud_estado() {
  local lista
  lista=$(tf state list) || { echo "ERROR: no se puede leer el estado de Terraform"; return 1; }
  if [ -z "$lista" ]; then echo VMH_AUSENTE; else echo "$lista"; tf output; fi
}

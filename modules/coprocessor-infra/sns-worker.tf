# ***************************************
# IRSA for the sns-worker application
#
# S3 access to the coprocessor bucket plus kms:Sign / kms:GetPublicKey on a
# (possibly cross-account) KMS key, used to sign ciphertext attestations.
# ***************************************

resource "aws_iam_policy" "sns_worker" {
  count = var.enable_sns_worker_irsa ? 1 : 0

  name = var.sns_worker_role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AllowObjectActions"
        Effect   = "Allow"
        Action   = "s3:*Object"
        Resource = ["arn:aws:s3:::${aws_s3_bucket.coprocessor_bucket.id}/*"]
      },
      {
        Sid      = "AllowListBucket"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = ["arn:aws:s3:::${aws_s3_bucket.coprocessor_bucket.id}"]
      },
      {
        Sid    = "AllowSignOnSnsWorkerKey"
        Effect = "Allow"
        Action = [
          "kms:GetPublicKey",
          "kms:Sign",
        ]
        Resource = var.sns_worker_kms_key_arn
      },
    ]
  })
}

module "iam_assumable_role_sns_worker" {
  count = var.enable_sns_worker_irsa ? 1 : 0

  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role-with-oidc"
  version = "5.48.0"

  provider_url                  = data.aws_eks_cluster.cluster.identity[0].oidc[0].issuer
  create_role                   = true
  role_name                     = var.sns_worker_role_name
  oidc_fully_qualified_subjects = ["system:serviceaccount:${var.sns_worker_namespace}:${var.sns_worker_service_account_name}"]
  role_policy_arns              = [aws_iam_policy.sns_worker[0].arn]
}

resource "kubernetes_service_account" "sns_worker" {
  count = var.enable_sns_worker_irsa && var.sns_worker_create_service_account ? 1 : 0

  metadata {
    name      = var.sns_worker_service_account_name
    namespace = var.sns_worker_namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = module.iam_assumable_role_sns_worker[0].iam_role_arn
    }
  }
}

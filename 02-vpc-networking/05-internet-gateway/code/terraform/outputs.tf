output "vpc_id" {
  value = aws_vpc.this.id
}

output "internet_gateway_id" {
  value = aws_internet_gateway.this.id
}

output "web_instance_id" {
  value = var.create_web_server ? aws_instance.landing[0].id : ""
}

output "web_private_ip" {
  value = var.create_web_server ? aws_instance.landing[0].private_ip : ""
}

output "web_public_ip" {
  description = "Empty when the instance has no public IP (the incident)"
  value = (
    !var.create_web_server ? "" :
    var.attach_elastic_ip ? aws_eip.web[0].public_ip :
    aws_instance.landing[0].public_ip
  )
}

output "vpc_id" {
  value = aws_vpc.this.id
}

output "route_tables" {
  description = "Route table IDs by role"
  value = {
    main   = aws_default_route_table.main.id
    public = aws_route_table.public.id
    app    = { for k, rt in aws_route_table.app : k => rt.id }
    data   = aws_route_table.data.id
  }
}

output "subnet_ids" {
  value = {
    public   = [for s in aws_subnet.public : s.id]
    app      = [for s in aws_subnet.app : s.id]
    data     = [for s in aws_subnet.data : s.id]
    payments = [for s in aws_subnet.payments : s.id]
  }
}
